"""Exercise the signed updater, native consent window and exit helper on a synthetic game route."""
import argparse
import ctypes
from ctypes import wintypes
from datetime import datetime, timedelta, timezone
import hashlib
import json
import os
from pathlib import Path
import shutil
import struct
import subprocess
import tempfile
import time

FILES = ('winmm', 'wsock32')
K = ctypes.WinDLL('kernel32', use_last_error=True)
K.CreateFileW.argtypes = (wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, wintypes.LPVOID,
                          wintypes.DWORD, wintypes.DWORD, wintypes.HANDLE)
K.CreateFileW.restype = wintypes.HANDLE
K.CloseHandle.argtypes = (wintypes.HANDLE,)
INVALID = ctypes.c_void_p(-1).value


def exclusive(path):
    return K.CreateFileW(str(path), 0xC0000000, 0, None, 4, 0x80, None)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def wait(check, label, seconds=24):
    end = time.monotonic() + seconds
    while time.monotonic() < end:
        if check():
            return
        time.sleep(.05)
    raise AssertionError('Timed out waiting for ' + label)


def write(path, value):
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes((json.dumps(value) + '\n').encode('utf-8'))


def setup(args, folder):
    apps = folder / 'steamapps'
    root = apps / 'common/Synthetic Game'
    bin_dir = root / 'bin/win64'
    bin_dir.mkdir(parents=True)
    source = root / 'native-loader/test-update-source'
    source.mkdir(parents=True)
    # One installed depot, one ordinary file. The test never consults a Steam installation.
    (apps / 'appmanifest_4000.acf').write_text('"AppState" { "appid" "4000" "installdir" "Synthetic Game" "StateFlags" "4"'
                                               ' "InstalledDepots" { "1" { "manifest" "2" } } }', encoding='ascii')
    cache = folder / 'depotcache'
    cache.mkdir()
    entry = b'\x0a\x08game.txt'
    payload = b'\x0a' + bytes([len(entry)]) + entry
    meta = b'\x08\x01\x10\x02\x20\x00'
    (cache / '1_2.manifest').write_bytes(struct.pack('<II', 0x71F617D0, len(payload)) + payload +
                                          struct.pack('<II', 0x1F4812BE, len(meta)) + meta +
                                          struct.pack('<III', 0x1B81B817, 0, 0x32C415AB))
    exe = (root / 'gmod_win64.exe') if args.launcher else (bin_dir / 'gmod.exe')
    shutil.copyfile(args.host, exe)
    if args.launcher:
        shutil.copyfile(args.launcher, bin_dir / 'launcher.dll')
    write(root / 'native-loader/config.json', {'schema': 1, 'allow': {'workshop': []}})
    old = {}
    for name in FILES:
        dll = name + '.dll'
        shutil.copyfile(args.old / dll, bin_dir / dll)
        old[name] = digest((bin_dir / dll).read_bytes())
        (bin_dir / (name + '.pdb')).write_bytes(name.encode())
    stem = 'gmod-native-loader-0.17.0'
    files = {}
    for name in FILES:
        dll = name + '.dll'
        image = (args.new / dll).read_bytes()
        asset = stem + '-' + dll
        (source / asset).write_bytes(image)
        files['bin/win64/' + dll] = dict(asset=asset, size=len(image), sha256=digest(image))
    now = datetime.now(timezone.utc)
    stamp = lambda dt: dt.strftime('%Y-%m-%dT%H:%M:%SZ')
    record = dict(schema=1, sequence=7, issued=stamp(now-timedelta(days=1)), expires=stamp(now+timedelta(days=1)),
                  disabled=False, known=[dict(version='0.16.0', **old)], revoked=[],
                  release=dict(version='0.17.0', url='https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases/tag/v0.17.0',
                               zip=dict(asset=stem+'+1234abcd.zip', size=20, sha256='e'*64), files=files))
    publish(args, source, record)
    return root, exe, source, record


def publish(args, source, record):
    file = source / 'loader-update.json'
    write(file, record)
    subprocess.run([args.nlctl, 'sign', '--purpose', 'loader-update', '--key',
                    args.repo / 'loader/tests/keys/test-only.json', file], check=True, capture_output=True)


def scenario(args, folder, case):
    root, exe, source, record = setup(args, folder)
    state = root / 'native-loader'
    updates = state / 'updates'
    before_config = (state / 'config.json').read_bytes()
    marker = root / 'review.txt'
    env = dict(os.environ, NATIVE_LOADER_EXIT_REPORT='quiet', NATIVE_LOADER_LOADING_WINDOW='off')
    env.pop('NATIVE_LOADER_DISABLE', None)
    def game(*argv):
        return subprocess.Popen([str(exe), *map(str, argv), '+gmod_language', 'en'], env=env, cwd=root,
                                creationflags=subprocess.CREATE_NO_WINDOW)
    def start(*extra):
        return game(root / 'entry.txt', state / 'logs/loader.log', *extra).wait(timeout=35)
    def phase():
        try:
            return json.loads((updates / 'journal.json').read_bytes())['phase']
        except (OSError, ValueError):
            return ''
    def check_files(expected):
        for name in FILES:
            dll = name + '.dll'
            assert (root / 'bin/win64' / dll).read_bytes() == (expected / dll).read_bytes(), (case, dll)
    def wait_phase(wanted):
        try:
            wait(lambda: phase() == wanted, wanted)
        except AssertionError as e:
            log = updates / 'update.log'
            raise AssertionError((case, wanted, phase(), log.read_text(encoding='utf-8') if log.exists() else 'no log')) from e
    assert start() == 0 and not updates.exists()  # no background check on the normal entry point
    if case == 'missing':
        (source / 'loader-update.json').unlink()
    if case == 'decline':
        (source / 'decline').touch()
    if case == 'truncated':
        (source / record['release']['files']['bin/win64/wsock32.dll']['asset']).write_bytes(b'MZ')
    if case in ('wrong-name','wrong-version','wrong-pe'):
        image = b'not a PE file' if case == 'wrong-pe' else (args.old / ('wsock32.dll' if case == 'wrong-name' else 'winmm.dll')).read_bytes()
        entry = record['release']['files']['bin/win64/winmm.dll']
        entry.update(sha256=digest(image),size=len(image))
        (source / entry['asset']).write_bytes(image)
        publish(args, source, record)
    if case == 'repair':
        hashes = record['known'][0]
        foreign = state/'original/winmm.dll'
        foreign.parent.mkdir()
        foreign.write_bytes(b'original sound mod')
        original = {'dll_sha256': digest(foreign.read_bytes()).upper(), 'pdb_sha256': None}
        receipt_before = dict(schema=1,version='0.16.0',dll_sha256=hashes['winmm'].upper(),pdb_sha256=digest(b'winmm').upper(),
                              wsock32=dict(dll_sha256=hashes['wsock32'].upper(),pdb_sha256=digest(b'wsock32').upper()),original=original)
        write(state/'bootstrap-install.json',receipt_before)
        saved_receipt = (state/'bootstrap-install.json').read_bytes()
    (source / 'hold').touch()
    p = game('--review-update', marker)
    lock = INVALID
    try:
        wait(lambda: marker.exists() or p.poll() is not None, 'review window', 40)
        assert marker.exists(), (case, p.poll())
        message = marker.read_text(encoding='utf-8')
        if case in ('missing', 'decline', 'truncated','wrong-name','wrong-version','wrong-pe'):
            expected = {'missing': 'No update information', 'decline': 'Declined.', 'truncated': 'wrong length',
                        'wrong-name':'identity','wrong-version':'version','wrong-pe':'image header'}[case]
            assert expected in message and not phase(), (case, message)
            check_files(args.old)
            return
        assert message.startswith('Both files are ready.'), (case, message)
        wait_phase('pending')
        check_files(args.old)
        if case in ('race','edited'):
            assert start() == 0 and phase() == 'pending'
            lock = exclusive(state / 'lock')
            assert lock != INVALID, 'could not hold the deployment lock'
        if case == 'offline':
            (source / 'loader-update.json').unlink()
        if case in ('kill', 'renew','revoked'):
            record['sequence'] += 1
            record['disabled'] = case == 'kill'
            if case == 'revoked':
                record['revoked'].append(record['release']['files']['bin/win64/wsock32.dll']['sha256'])
            publish(args, source, record)
        if case in ('mid-swap','interrupted'):
            (source/('hold-swap' if case == 'mid-swap' else 'interrupt-swap')).touch()
        if case == 'steam-owned':
            path = b'bin/win64/wsock32.dll'
            entry = b'\x0a'+bytes([len(path)])+path
            payload = b'\x0a'+bytes([len(entry)])+entry
            depot = folder/'depotcache/1_2.manifest'
            previous = depot.read_bytes()
            offset = 8+struct.unpack_from('<I',previous,4)[0]
            depot.write_bytes(struct.pack('<II',0x71F617D0,len(payload))+payload+previous[offset:])
        (source / 'hold').unlink()
        assert p.wait(timeout=20) == 0
        if case == 'edited':
            dll = root/'bin/win64/winmm.dll'
            def replace_with_foreign():
                try:
                    dll.write_bytes(b'someone else installed a sound mod')
                    return True
                except PermissionError:
                    return False
            wait(replace_with_foreign,'observer to release the old winmm')
            K.CloseHandle(lock)
            lock = INVALID
            wait_phase('cancelled')
            assert dll.read_bytes()==b'someone else installed a sound mod'
            assert (root/'bin/win64/wsock32.dll').read_bytes()==(args.old/'wsock32.dll').read_bytes()
            return
        if case == 'steam-owned':
            wait(lambda: (updates/'last-result.txt').is_file(),'Steam ownership refusal')
            assert 'Steam owns' in (updates/'last-result.txt').read_text(encoding='utf-8')
            assert phase()=='pending'
            check_files(args.old)
            return
        if case == 'race':
            # The helper has its own mapped copy and is waiting for the deployment lock.
            file = next(updates.glob('helper-*.dll'))
            command = '"{}" "{}",NativeLoaderUpdate'.format(Path(os.environ['SystemRoot']) / 'System32/rundll32.exe',file)
            assert subprocess.run(command, timeout=8, check=True, creationflags=subprocess.CREATE_NO_WINDOW).returncode == 0
            for name in FILES:
                dll = root / 'bin/win64' / (name + '.dll')
                def rename():
                    try:
                        dll.rename(dll.with_suffix('.aside'))
                    except PermissionError:
                        return False
                    dll.with_suffix('.aside').rename(dll)
                    return True
                wait(rename, 'observer to release ' + dll.name)
            assert phase() == 'pending'
            K.CloseHandle(lock)
            lock = INVALID
        if case in ('kill','revoked'):
            wait_phase('cancelled')
            check_files(args.old)
            return
        if case == 'offline':
            wait(lambda: (updates/'last-result.txt').exists(), 'offline deferral')
            assert phase() == 'pending'
            check_files(args.old)
            publish(args, source, record)
            assert start() == 0
        if case in ('mid-swap','interrupted'):
            winmm = root/'bin/win64/winmm.dll'
            target = digest((args.new/'winmm.dll').read_bytes())
            wait(lambda: phase()=='swapping' and digest(winmm.read_bytes())==target, 'first real rename')
            assert (root/'bin/win64/wsock32.dll').read_bytes()==(args.old/'wsock32.dll').read_bytes()
            status = root/'garrysmod/data/native-loader/status.json'
            previous_status = status.read_bytes()
            assert start() == 0 and status.read_bytes()==previous_status, 'a mixed start performed loader work'
            if case == 'interrupted':
                wait_phase('rolled_back')
                check_files(args.old)
                return
            (source/'hold-swap').unlink()
        wait_phase('trial')
        check_files(args.new)
        for name in FILES:
            assert not (root / 'bin/win64' / (name+'.pdb')).exists()
            assert (updates / 'backup/0.16.0' / (name+'.pdb')).read_bytes() == name.encode()
        if case in ('rollback', 'retry'):
            for switch in ('command', 'file', 'environment'):
                if switch == 'file': (state/'disable').touch()
                if switch == 'environment': env['NATIVE_LOADER_DISABLE'] = '1'
                assert start(*(['-nonativeloader'] if switch == 'command' else [])) == 0
                (state/'disable').unlink(missing_ok=True)
                env.pop('NATIVE_LOADER_DISABLE', None)
                assert json.loads((updates/'journal.json').read_bytes())['attempts'] == 0
            (source/'fail-trial').touch()
            assert start() == 83
            if case == 'rollback': assert start() == 83
            (source/'fail-trial').unlink()
        assert start() == 0
        if case == 'rollback':
            wait_phase('rolled_back')
            check_files(args.old)
            assert '0.17.0' in json.loads((updates/'history.json').read_bytes())['failed']
            assert not (state/'bootstrap-install.json').exists()
        else:
            wait_phase('committed')
            check_files(args.new)
            receipt = json.loads((state/'bootstrap-install.json').read_bytes())
            assert receipt['dll_sha256'] == digest((args.new/'winmm.dll').read_bytes()).upper()
            assert receipt['wsock32']['pdb_sha256'] is None
            if case == 'repair':
                assert receipt['original'] == original
                journal = json.loads((updates/'journal.json').read_bytes())
                helper = updates / ('helper-'+journal['helper']+'.dll')
                command = '"{}" "{}",NativeLoaderRepair'.format(Path(os.environ['SystemRoot'])/'System32/rundll32.exe',helper)
                subprocess.run(command,
                               check=True, timeout=30, creationflags=subprocess.CREATE_NO_WINDOW)
                wait_phase('rolled_back')
                check_files(args.old)
                assert (state/'bootstrap-install.json').read_bytes() == saved_receipt
                assert foreign.read_bytes()==b'original sound mod'
        assert (state/'config.json').read_bytes() == before_config
    finally:
        (source/'hold').unlink(missing_ok=True)
        if lock != INVALID: K.CloseHandle(lock)
        p.wait(timeout=40)


def main():
    p = argparse.ArgumentParser()
    for name in ('host', 'old', 'new', 'repo', 'nlctl', 'scratch'):
        p.add_argument('--' + name, type=Path, required=True)
    p.add_argument('--launcher', type=Path)
    args = p.parse_args()
    assert args.scratch.resolve().is_relative_to((args.repo/'out').resolve())
    args.scratch.mkdir(parents=True, exist_ok=True)
    # Retain a failed library for inspection. The observer can hold an image briefly after a successful test.
    base = Path(tempfile.mkdtemp(dir=args.scratch, prefix='run-'))
    for case in ('missing', 'decline', 'truncated', 'wrong-name','wrong-version','wrong-pe',
                 'race', 'retry', 'rollback', 'offline', 'kill', 'renew','revoked','edited','steam-owned','mid-swap',
                 'interrupted','repair'):
        scenario(args, base / case, case)
        print(case, 'passed', flush=True)
        def cleanup():
            try:
                shutil.rmtree(base / case)
                return True
            except (PermissionError, OSError):
                return False
        wait(cleanup, 'synthetic observer exit and cleanup')
    base.rmdir()


if __name__ == '__main__':
    main()
