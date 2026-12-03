"""CTest for M3: kills nl_fault_host (the deployer, built for tests) just before each file-system
change of a deployment, runs recovery, and checks that the game folder is then exactly as it was
before the deployment or exactly as after it.

Scenarios on gmapack-built packages: a first deployment, an upgrade (new runtime version; root files
replaced, added and removed; the runtime's unchanged payload file linked into its new folder), a
rollback, an uninstall, and an upgrade whose runtime payload did not change (its folder kept, ADR 0312).
These runs are real process kills on the real, durable file system. test_deploy.cpp covers the same scenarios in process, adding interrupted
recoveries and a failure at every change (nl_fault_host --fail-at does the same from outside, for
manual runs). All files go to --scratch.
"""

import argparse
import hashlib
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

KILLED = 99


def check(condition, message):
    if not condition:
        sys.exit('deploy_faults failed: ' + message)


def write_package(folder, manifest_fields, files):
    """Writes a package folder; native/ files are listed in native/manifest.json with real hashes."""
    shutil.rmtree(folder, ignore_errors=True)
    for rel, data in files.items():
        path = folder / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
    listed = {rel: {'size': len(data), 'sha256': hashlib.sha256(data).hexdigest()} for rel, data in files.items()}
    manifest = {'schema': 1, **manifest_fields, 'files': listed}
    (folder / 'native' / 'manifest.json').write_text(json.dumps(manifest, indent=1), encoding='utf-8')
    (folder / 'addon.json').write_text(json.dumps({'title': folder.name, 'type': 'servercontent', 'tags': []}),
                                       encoding='utf-8')
    return folder


def pack(gmapack, folder, out):
    out.parent.mkdir(parents=True, exist_ok=True)
    proc = subprocess.run([sys.executable, '-I', '-B', gmapack, 'create', '--folder', str(folder), '--out', str(out),
                           '--timestamp', '1700000000', '--quiet', '--force'], capture_output=True, text=True)
    check(proc.returncode == 0, f'gmapack: {proc.stderr}')


MOD = 'native/root/rtx-remix/mods/fault_mod/'


def version(game, src, gmapack, n):
    """Puts version n (1, 2 or 3) of a runtime and a root-files package into the game's addons folder.
    The runtime's shared.dll is the same in every version, so an upgrade links it (ADR 0312); version 3's
    runtime payload is version 2's, so its folder is kept."""
    payload = min(n, 2)
    runtime = {'native/payload/runtime/d3d9.dll': f'MZ-runtime-{payload}'.encode(),
               'native/payload/runtime/shared.dll': b'MZ-shared',
               'native/payload/config/rtx.conf': f'rtx.version = {payload}\n'.encode()}
    mods = ({MOD + 'mod.usda': b'#usda v1\n', MOD + 'a.dds': b'A'} if n == 1 else
            {MOD + 'mod.usda': f'#usda v{n}\n'.encode(), MOD + 'textures/b.dds': b'B'})
    pack(gmapack, write_package(src / f'runtime{n}', {'id': 'fault-runtime', 'version': f'{n}.0.0', 'kinds': ['remix-runtime'],
                                                      'remix': {'entry': 'runtime/d3d9.dll'}}, runtime),
         game / 'garrysmod' / 'addons' / 'runtime.gma')
    pack(gmapack, write_package(src / f'mods{n}', {'id': 'fault-mods', 'version': f'{n}.0.0', 'kinds': ['root-files'],
                                                   'root_files': [{'path': 'rtx-remix/mods/fault_mod'}]}, mods),
         game / 'garrysmod' / 'addons' / 'mods.gma')


def snapshot(root, source_roots=()):
    """Every file (path -> SHA-256) and folder below the game folder, except the journal and lock."""
    out = {}
    for path in sorted(root.rglob('*')):
        rel = path.relative_to(root).as_posix()
        if rel in ('native-loader/state.json', 'native-loader/lock'):
            continue
        out[rel] = '<folder>' if path.is_dir() else hashlib.sha256(path.read_bytes()).hexdigest()
    # Include the private link topology and the logical journal generation. Absolute file IDs and
    # fresh timestamps differ between replicas. Verify the actual timestamps and hashes separately.
    private = root / 'native-loader' / 'packages'
    first_name = {}
    for file in sorted(private.rglob('*')):
        if file.is_file():
            info = file.stat()
            rel = file.relative_to(root).as_posix()
            out[rel] = (out[rel], first_name.setdefault((info.st_dev, info.st_ino), rel))
    journal = root / 'native-loader' / 'state.json'
    if journal.exists():
        j = json.loads(journal.read_text(encoding='utf-8'))
        current = {f['path']: f['sha256'] for f in (j['current'] or {}).get('files', [])}
        for which in ('current', 'previous'):
            for p in (j[which] or {}).get('packages', []):
                # The synthetic sources live in the same relative addon folder in every replica.
                if p['source'] == 'local':
                    for replica in (root, *source_roots):
                        directory = replica.resolve() / 'garrysmod/addons'
                        if Path(p['location']).parent == directory:
                            p['location'] = 'garrysmod/addons/' + Path(p['location']).name
                            break
            for f in (j[which] or {}).get('files', []):
                rel = f['path']
                if which == 'previous' and not rel.startswith('native-loader/packages/') and current.get(rel) != f['sha256']:
                    rel = j['previous_backup'] + '/' + rel
                file = root / rel
                check(file.stat().st_mtime_ns // 100 + 116444736000000000 == f['mtime'], f'{which} timestamp: {rel}')
                check(file.stat().st_size == f['size'] and hashlib.sha256(file.read_bytes()).hexdigest() == f['sha256'],
                      f'{which} data: {rel}')
                f['mtime'] = '<verified on disk>'  # fresh extractions in different trials have different real FILETIMEs
        check(j['next'] > max((j[w] or {}).get('generation', 0) for w in ('current', 'previous')), 'generation counter')
        out['<next>'] = j.pop('next')
        # A recovered first install can leave an empty journal where none existed before.
        if j['current'] or j['previous'] or j['hold'] is not None or j['dirs'] or j['retired'] or j.get('originals') or j['pending'] or j['previous_backup']:
            out['<journal>'] = json.dumps(j, sort_keys=True)
    out.setdefault('<next>', 1)
    return out


def copy(src, dst):
    shutil.rmtree(dst, ignore_errors=True)
    names = {}
    def copy_file(source, target):
        info = os.stat(source)
        key = info.st_dev, info.st_ino
        if key in names:
            os.link(names[key], target)
        else:
            shutil.copy2(source, target)
            names[key] = target
    shutil.copytree(src, dst, copy_function=copy_file)


class Host:
    def __init__(self, exe):
        self.exe = exe

    def run(self, command, root, kill=None, fail=None, no_links=False):
        cmd = [self.exe, command, str(root)]
        if no_links:
            cmd.append('--no-links')
        if kill:
            cmd += ['--kill-at', str(kill)]
        if fail:
            cmd += ['--fail-at', str(fail)]
        proc = subprocess.run(cmd, capture_output=True, text=True, encoding='utf-8')  # the host writes UTF-8
        report = json.loads(proc.stdout) if proc.returncode in (0, 1) and proc.stdout.strip() else None
        return proc.returncode, report, proc.stderr

    def settle(self, root):
        """Recovery: undo an interrupted transaction, finish clean-up. Must succeed."""
        code, report, err = self.run('recover', root)
        check(code == 0, f'recovery failed ({code}): {report} {err}')
        journal = json.loads((root / 'native-loader' / 'state.json').read_text(encoding='utf-8')) \
            if (root / 'native-loader' / 'state.json').exists() else None
        check(journal is None or (journal['pending'] is None and not journal['retired']), f'recovery left work: {journal}')
        check(not (root / 'native-loader' / 'staging').exists(), 'recovery left the staging folder')


def kill_everywhere(host, scratch, before, command, *, links=0, no_links=False):
    """Kills `command` before each of its changes in turn; returns the number of changes."""
    done = scratch / 'after'
    copy(before, done)
    code, report, err = host.run(command, done, no_links=no_links)
    check(code == 0, f'{command} without faults: {code} {report} {err}')
    check(len(report['link_steps']) == links, f"expected {links} link steps: {report}")
    work = scratch / 'work'
    replicas = (scratch.parent / 'game', before, done, work)
    old_state, new_state = snapshot(before, replicas), snapshot(done, replicas)
    counters = {old_state.pop('<next>'), new_state.pop('<next>')}
    check(old_state != new_state, f'{command} changed nothing')
    n = 1
    while True:
        copy(before, work)
        code, report, err = host.run(command, work, kill=n, no_links=no_links)
        if code == 0:
            break  # finished before change n
        check(code == KILLED, f'{command} killed before change {n}: exit {code} {report} {err}')
        host.settle(work)
        state = snapshot(work, replicas)
        check(state.pop('<next>') in counters, f'{command} killed before change {n}: unexpected next transaction')
        if state not in (old_state, new_state):
            different = [key for key in sorted(state.keys() | old_state.keys()) if state.get(key) != old_state.get(key)]
            check(False, f'{command} killed before change {n}: mixed state; differs from the old in {different[:6]}')
        n += 1
    return n - 1


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument('--host', required=True)
    ap.add_argument('--gmapack', required=True)
    ap.add_argument('--scratch', required=True)
    a = ap.parse_args()

    scratch = Path(a.scratch)
    shutil.rmtree(scratch, ignore_errors=True)
    host = Host(a.host)
    game = scratch / 'game'
    (game / 'bin' / 'win64').mkdir(parents=True)
    (game / 'bin' / 'win64' / 'gmod.exe').write_bytes(b'')
    (game / 'garrysmod' / 'cfg').mkdir(parents=True)
    (game / 'native-loader').mkdir()
    (game / 'native-loader' / 'config.json').write_text(json.dumps(
        {'schema': 1, 'allow': {'local': ['garrysmod/addons/runtime.gma', 'garrysmod/addons/mods.gma']}}), encoding='utf-8')
    version(game, scratch / 'src', a.gmapack, 1)

    counts = {}
    fresh = scratch / 'states' / 'fresh'
    copy(game, fresh)
    counts['first deployment'] = kill_everywhere(host, scratch / 'first', fresh, 'apply')

    check(host.run('apply', game)[0] == 0, 'deploying version 1')
    version(game, scratch / 'src', a.gmapack, 2)
    upgrade = scratch / 'states' / 'upgrade'
    copy(game, upgrade)
    counts['upgrade linking a file'] = kill_everywhere(host, scratch / 'upgrade', upgrade, 'apply', links=1)
    counts['upgrade after a refused link'] = kill_everywhere(host, scratch / 'fallback', upgrade, 'apply',
                                                            links=1, no_links=True)

    check(host.run('apply', game)[0] == 0, 'deploying version 2')
    upgraded = scratch / 'states' / 'upgraded'
    copy(game, upgraded)
    # Prove the comparison detects losing ownership and a changed hold without any disk change.
    state_path = upgraded / 'native-loader/state.json'
    saved = state_path.read_bytes()
    reference = snapshot(upgraded)
    for change in ('ownership', 'hold'):
        j = json.loads(saved)
        if change == 'ownership':
            j['current']['files'].pop()
        else:
            j['hold'] = []
        state_path.write_text(json.dumps(j), encoding='utf-8')
        check(snapshot(upgraded) != reference, f'snapshot overlooked {change}')
    state_path.write_bytes(saved)
    counts['rollback'] = kill_everywhere(host, scratch / 'rollback', upgraded, 'rollback')
    counts['uninstall'] = kill_everywhere(host, scratch / 'uninstall', upgraded, 'uninstall')

    version(game, scratch / 'src', a.gmapack, 3)
    same_payload = scratch / 'states' / 'same-payload'
    copy(game, same_payload)
    counts['upgrade keeping the payload folder'] = kill_everywhere(host, scratch / 'same-payload', same_payload, 'apply')

    for name, n in counts.items():
        check(n >= 5, f'{name}: only {n} changes; the scenario is not doing what it should')
    shutil.rmtree(scratch, ignore_errors=True)
    print('deploy_faults OK: ' + ', '.join(f'{name} {n} changes' for name, n in counts.items()))


if __name__ == '__main__':
    main()
