"""Exercise the non-RTX accelerator with a schema-1 fixture package, real proxy and synthetic filesystem searches."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))
from busy_computer import PATIENCE, keep_normal_priority  # noqa: E402

LUAJIT_SKIP = 77


def find_luajit():
    return shutil.which('luajit') or next((str(p) for p in [
        Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'] if p.is_file()), None)


def autorun_decides(luajit, repo, status, listing):
    """The add-on's real autorun, under the LuaJIT harness, given a start's real status.json and what that start's
    file system answered for the grant's virtual search. Returns 'loaded' or 'refused'."""
    tools = repo / 'tools/tests'
    done = subprocess.run([luajit, str(tools / 'load_accel_harness.lua'),
                           str(repo / 'fs_accel/addon/lua/autorun/!!!!!nlloadaccel.lua'),
                           str(repo / 'companion/nativeloader/lua/nativeloader/menu/load_accel.lua'),
                           'grant-report', str(status), listing], capture_output=True, text=True, timeout=PATIENCE)
    assert done.returncode == 0, done.stdout + done.stderr
    for verdict in ('loaded', 'refused'):
        if 'PASS grant-report ' + verdict in done.stdout:
            return verdict
    raise AssertionError(done.stdout)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ('host', 'proxy', 'runtime', 'fixtures', 'scratch'):
        parser.add_argument('--' + arg, type=Path, required=True)
    parser.add_argument('--launcher', type=Path)
    parser.add_argument('--integrated', action='store_true',
                        help='the proxy reports both capabilities: also run its status.json through the real autorun')
    args = parser.parse_args()
    keep_normal_priority()
    luajit = find_luajit() if args.integrated else None
    if args.integrated and not luajit:
        print('SKIP LuaJIT is not installed')
        sys.exit(LUAJIT_SKIP)
    repo = Path(__file__).resolve().parents[3]
    assert args.scratch.resolve().is_relative_to(repo / 'out')
    args.scratch.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ, NATIVE_LOADER_EXIT_REPORT='off', NATIVE_LOADER_LOADING_WINDOW='off')
    for key in ('NATIVE_LOADER_DISABLE', 'DXVK_CONFIG_FILE', 'DXVK_RTX_CONFIG_FILE'):
        env.pop(key, None)
    with tempfile.TemporaryDirectory(dir=args.scratch) as tmp:
        work = Path(tmp)
        package = work / 'package'
        subprocess.run([sys.executable, '-B', str(repo / 'tools/package_runtime.py'), '--runtime', str(args.runtime),
                        '--out', str(package), '--id', 'gmod-rtx-remix', '--version', '1.0.0', '--no-system-vulkan'],
                       capture_output=True, timeout=PATIENCE, check=True)
        manifest_path = package / 'native/manifest.json'
        manifest = json.loads(manifest_path.read_bytes())
        tree = 'garrysmod/addons/nlloadaccel'
        client = 'garrysmod/lua/bin/gmcl_nlfsaccel_win64.dll'
        server = 'garrysmod/lua/bin/gmsv_nlfsaccel_win64.dll'
        script = tree + '/lua/autorun/!!!!!nlloadaccel.lua'
        other = 'garrysmod/addons/rtx_only'
        manifest.update(kinds=[*manifest['kinds'], 'lua-addon', 'lua-binary-module'], requires_remix=True,
                        root_files=[{'path': path} for path in (tree, client, server, other)])
        for path in (script, tree + '/lua/nlloadaccel/helper.lua', client, server, other + '/lua/autorun/test.lua'):
            source = package / 'native/root' / path
            source.parent.mkdir(parents=True, exist_ok=True)
            data = b'-- fixture\n' if path.endswith('.lua') else b'verified fixture bytes'
            source.write_bytes(data)
            manifest['files']['native/root/' + path] = {'size': len(data), 'sha256': hashlib.sha256(data).hexdigest()}
        manifest_path.write_text(json.dumps(manifest), encoding='utf-8')
        root = work / 'game'
        bin_dir = root / 'bin/win64'
        bin_dir.mkdir(parents=True)
        if args.launcher:
            exe = root / 'gmod_win64.exe'
            proxy = bin_dir / 'wsock32.dll'
            shutil.copy2(args.launcher, bin_dir / 'launcher.dll')
        else:
            exe = bin_dir / 'gmod.exe'
            proxy = bin_dir / 'winmm.dll'
        shutil.copy2(args.host, exe)
        shutil.copy2(args.proxy, proxy)
        if args.launcher:  # the forwarding wsock32.dll hands the start to the loader's winmm.dll beside it (ADR 0324)
            shutil.copy2(Path(args.proxy).with_name('winmm.dll'), bin_dir / 'winmm.dll')
        shutil.copy2(args.fixtures / 'filesystem_stdio.dll', bin_dir)
        (root / 'garrysmod/addons/user_addon').mkdir(parents=True)
        config = root / 'native-loader/config.json'
        config.parent.mkdir()
        status = root / 'garrysmod/data/native-loader/status.json'

        def settings(*, opt_in=True, rtx=False, cpu='off'):
            value = {'schema': 1, 'allow': {'subscribed_content': False, 'dev_folders': [str(package)]},
                     'diagnostics': {'memory_telemetry': 'off'}, 'remix': {'enabled': rtx},
                     'performance': {'processor_set': cpu}, 'load_accelerator': {'without_rtx': opt_in}}
            config.write_text(json.dumps(value), encoding='utf-8')

        def start(*args_, extra_env=None):
            probe = root / 'probe.json'
            probe.unlink(missing_ok=True)
            subprocess.run([exe, '--m5-probe', probe, bin_dir, *args_], env={**env, **(extra_env or {})}, cwd=root,
                           timeout=PATIENCE, check=True, creationflags=subprocess.CREATE_NO_WINDOW)
            return json.loads(probe.read_bytes()), json.loads(status.read_bytes())

        def expect_grant(result, grant):
            probe, report = result
            marker = 'accelerator-' + report['session_token'] + '.txt'
            assert report['process_id'] == probe['process_id'], report
            assert report['activation']['outcome'] in ('inactive', 'failed'), report['activation']
            for key in ('addons_a', 'addons_w'):
                names = set(probe[key].split('|'))
                assert names == ({'user_addon', 'nlloadaccel'} if grant else {'user_addon'}), (key, names, report)
            for key in ('grant_a', 'grant_w', 'grant_disk'):
                assert (probe[key] == marker) == grant, (key, probe[key], marker)
            assert ('nlloadaccel' not in report['session']['hidden_addons']) == grant
            assert not (status.parent / marker).exists(), 'marker outlived synthetic game'
            return report

        settings(opt_in=False)
        refused = start()
        expect_grant(refused, False)
        if luajit:
            assert autorun_decides(luajit, repo, status, refused[0]['grant_w']) == 'refused'
        settings(cpu='one-cache')
        granted = start()
        report = expect_grant(granted, True)
        if luajit:
            # I-2: the capabilities the start reported, its status.json and its hook's answer, through the real autorun.
            assert {'accelerator-without-rtx', 'processor-set'} <= set(report['capabilities']), report['capabilities']
            assert autorun_decides(luajit, repo, status, granted[0]['grant_w']) == 'loaded'
            # The same report with the grant's search unanswered (the marker gone, another process): refused.
            assert autorun_decides(luajit, repo, status, '') == 'refused'
        processor_note = next(note for note in report['session']['notes'] if note.startswith('processor set:'))
        print(processor_note)
        settings(rtx=True)
        # No launch switch turns RTX off for one start (M-1): -nortx is no option of this loader.
        _, active = start('-nortx')
        assert active['activation']['outcome'] == 'active', active['activation']
        failed = expect_grant(start(extra_env={'NL_M4_FAIL_ATTACH': '1'}), False)
        assert failed['activation']['outcome'] == 'failed'
        settings()
        for name in (script, client, server):
            target = root / name
            orig, stamp = target.read_bytes(), target.stat()
            target.write_bytes(bytes([orig[0] ^ 1]) + orig[1:])
            os.utime(target, ns=(stamp.st_atime_ns, stamp.st_mtime_ns))
            report = expect_grant(start(), False)
            assert any('SHA-256 changed' in note for note in report['session']['notes']), report
            target.write_bytes(orig)
            os.utime(target, ns=(stamp.st_atime_ns, stamp.st_mtime_ns))
        extra = root / tree / 'lua/autorun/extra.lua'
        extra.write_bytes(b'-- outside journal')
        expect_grant(start(), False)
        extra.unlink()

        ready = root / 'ready'
        child = subprocess.Popen([exe, '--m4-hold', ready], cwd=root, env=env, creationflags=subprocess.CREATE_NO_WINDOW)
        try:
            deadline = time.monotonic() + PATIENCE
            while not ready.exists():
                assert child.poll() is None and time.monotonic() < deadline, 'grant holder did not reach its entry'
                time.sleep(.025)
            token = json.loads(status.read_bytes())['session_token']
            marker = 'accelerator-' + token + '.txt'
            observed, _ = start('-nonativeloader')
            assert observed['grant_disk'] == marker and observed['grant_a'].startswith('!'), observed
            assert observed['grant_w'].startswith('!'), observed
        finally:
            child.kill()
            child.wait(timeout=PATIENCE)
        assert not (status.parent / marker).exists()
        (status.parent / marker).write_bytes(b'stale')
        for case in ('launch', 'environment', 'disable-file', 'no-loader'):
            switches = {}
            flags = []
            if case == 'launch':
                flags.append('-nonativeloader')
            elif case == 'environment':
                switches['NATIVE_LOADER_DISABLE'] = '1'
            elif case == 'disable-file':
                (config.parent / 'disable').touch()
            else:
                proxy.rename(proxy.with_suffix('.aside'))
            observed, _ = start(*flags, extra_env=switches)
            assert observed['grant_disk'] == marker and observed['grant_w'].startswith('!'), (case, observed)
            if luajit and case == 'launch':
                # A report and a marker a power cut left, in a start the loader did not take: refused.
                assert autorun_decides(luajit, repo, status, observed['grant_w']) == 'refused'
            (config.parent / 'disable').unlink(missing_ok=True)
        proxy.with_suffix('.aside').rename(proxy)
        manifest['id'] = 'another-runtime'
        manifest_path.write_text(json.dumps(manifest), encoding='utf-8')
        report = expect_grant(start(), False)
        assert any('owner is not allowlisted' in note for note in report['session']['notes'])
        # M-3: the loader's next start removed the marker nobody held.
        assert not (status.parent / marker).exists(), 'stale grant marker kept'
    print('PASS verified folder, module hashes, foreign owner, failed RTX, concurrent and stale grants, three off switches'
          + (', the real autorun with the real report' if luajit else ''))


if __name__ == '__main__':
    main()
