"""CTest for M3: kills nl_fault_host (the deployer, built for tests) just before each file-system
change of a deployment, runs recovery, and checks that the game folder is then exactly as it was
before the deployment or exactly as after it.

Scenarios on gmapack-built packages: a first deployment, an upgrade (new runtime version; root files
replaced, added and removed; the runtime's unchanged payload file linked into its new folder), a
rollback, an uninstall, and an upgrade whose runtime payload did not change (its folder kept, ADR 0312).
Then recoveries while another program has a file open that they delete.
These runs are real process kills on the real, durable file system. test_deploy.cpp covers the same scenarios in process, adding interrupted
recoveries and a failure at every change (nl_fault_host --fail-at does the same from outside, for
manual runs). All files go to --scratch.
"""

import argparse
from contextlib import contextmanager
import ctypes
from ctypes import wintypes
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

KILLED = 99
# What the deployer's report says when another program (a virus scanner, the search indexer) has a file open: access
# denied (a deleted file whose name waits for that program), a sharing violation, a folder that such a name still fills.
HELD = re.compile(r'\(Windows error (?:5|32|145)\)')
PATIENCE = 60  # seconds for one kill point to pass undisturbed; without such a program the first trial does
kernel = ctypes.WinDLL('kernel32', use_last_error=True)
kernel.CreateFileW.argtypes = (wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, wintypes.LPVOID, wintypes.DWORD,
                               wintypes.DWORD, wintypes.HANDLE)
kernel.CreateFileW.restype = wintypes.HANDLE
kernel.CloseHandle.argtypes = (wintypes.HANDLE,)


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


def journal_says_something(j):
    return bool(j['current'] or j['previous'] or j['hold'] is not None or j['dirs'] or j['retired'] or j.get('originals') or
                j['pending'] or j['previous_backup'])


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
        if journal_says_something(j):
            out['<journal>'] = json.dumps(j, sort_keys=True)
    out.setdefault('<next>', 1)
    return out


def without_empty_folders(state, reference):
    """The state without the folders that hold no file and that `reference` does not have, in the journal's list too."""
    files = [key for key, value in state.items() if value != '<folder>' and not key.startswith('<')]
    extra = {key for key, value in state.items() if value == '<folder>' and key not in reference and
             not any(file.startswith(key + '/') for file in files)}
    out = {key: value for key, value in state.items() if key not in extra}
    if '<journal>' in out:
        journal = json.loads(out.pop('<journal>'))
        journal['dirs'] = [name for name in journal['dirs'] if name not in extra]
        if journal_says_something(journal):
            out['<journal>'] = json.dumps(journal, sort_keys=True)
    return out


def remove(folder):
    """Deletes a folder of this test, with some patience for a program that has a file of it open."""
    deadline = time.monotonic() + 30
    while True:
        shutil.rmtree(folder, ignore_errors=not folder.exists() or time.monotonic() < deadline)  # then with the reason
        if not folder.exists():
            return
        time.sleep(0.02)


def copy(src, dst):
    remove(dst)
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


def disturbed(report, err):
    """Whether a run met a file that another program had open, as far as it shows."""
    return bool(HELD.search(json.dumps(report) + err) or report and report['still_listed'])


def recover_once(host, root, states, counters, replicas):
    """One recovery after a kill: it undoes an interrupted transaction and finishes the clean-up, and must leave exactly
    one of `states`. Returns what is wrong, or None, and whether another program can be the reason."""
    code, report, err = host.run('recover', root)
    held = disturbed(report, err)
    if code != 0:
        return f'recovery failed ({code}): {report} {err}', held
    journal = root / 'native-loader' / 'state.json'
    left = json.loads(journal.read_text(encoding='utf-8')) if journal.exists() else None
    if left and (left['pending'] is not None or left['retired']):
        return f'recovery left work: {left}; {report}', held
    if (root / 'native-loader' / 'staging').exists():
        return f'recovery left the staging folder: {report}', held
    state = readable_state(root, replicas)
    if not state:
        return 'the folder cannot be read after the recovery', True
    if state.pop('<next>') not in counters:
        return 'unexpected next transaction', held
    if state in states:
        return None, held
    # The deployer keeps a folder that is not empty and need not say why. If it is empty by now, a deleted name was in it.
    held = held or any(without_empty_folders(state, reference) == reference for reference in states)
    different = {key for key in state.keys() | states[0].keys() if state.get(key) != states[0].get(key)}
    return f'mixed state; differs from the old in {sorted(different)[:6]}; {report}', held


@contextmanager
def scanned(path):
    """The file or folder open as a virus scanner or the search indexer has it: to read, sharing everything."""
    handle = kernel.CreateFileW(str(path), 1 if path.is_dir() else 0x80000000, 7, None, 3, 0x02000000, None)
    check(handle != ctypes.c_void_p(-1).value, f'cannot open {path}: Windows error {ctypes.get_last_error()}')
    try:
        yield
    finally:
        kernel.CloseHandle(handle)


def readable_state(root, replicas):
    """snapshot(), or None while Windows still lists a deleted file, which it opens for nobody."""
    try:
        return snapshot(root, replicas)
    except OSError:
        return None


def finished(host, command, before, done, replicas, **options):
    """Leaves in `done` what `command` makes of `before` without faults; returns the run's report and the state. Two runs
    in a row must agree, so that a folder which another program kept in place never becomes the reference."""
    deadline, state = time.monotonic() + PATIENCE, None
    while True:
        copy(before, done)
        code, report, err = host.run(command, done, **options)
        last, state, held = state, None, disturbed(report, err)
        check(code == 0 or held, f'{command} without faults: {code} {report} {err}')
        if not held:
            state = readable_state(done, replicas)
            if state and state == last:
                return report, state
        check(time.monotonic() < deadline, f'{command} without faults ends in another state each time: {report} {err}')


def deploy(host, game):
    """Deploys in the game folder itself, and again until a run finds nothing to do: that one also finishes what another
    program kept in place."""
    deadline = time.monotonic() + PATIENCE
    while True:
        code, report, err = host.run('apply', game)
        held = disturbed(report, err)
        check(code == 0 or held, f'apply: {code} {report} {err}')
        if report and report['outcome'] == 'unchanged' and not report['operations'] and not held:
            return
        check(time.monotonic() < deadline, f'apply never finds the deployment complete: {report} {err}')


def recover_beside_a_scanner(host, scratch, before, command, find):
    """Kills `command` before the first change at which `find` names something that a recovery deletes, and recovers while
    another program has it open. That recovery must succeed and show that something stays, and the run after the program
    let go must finish the job, as the report promises."""
    done, work = scratch / 'after', scratch / 'work'
    replicas = (scratch.parent / 'game', before, done, work)
    report, new_state = finished(host, command, before, done, replicas)
    states = [snapshot(before, replicas), new_state]
    counters = {state.pop('<next>') for state in states}
    for n in range(1, report['operations']):
        copy(before, work)
        code, report, err = host.run(command, work, kill=n)
        check(code == KILLED, f'{command} killed before change {n}: exit {code} {report} {err}')
        target = find(work)
        if target:
            break
    else:
        check(False, f'{command}: no change leaves what {find.__name__} looks for')
    name = target.relative_to(work).as_posix()
    with scanned(target):
        code, report, err = host.run('recover', work)
        check(code == 0, f'recovery beside a program that has {name} open failed ({code}): {report} {err}')
        check(disturbed(report, err), f'recovery beside a program that has {name} open did not show it: {report}')
    problem, _ = recover_once(host, work, states, counters, replicas)
    check(not problem, f'{command} killed before change {n}, {name} open during the first recovery: {problem}')
    print(f'ok  {command} killed before change {n}, {name} open during the recovery: the next run finishes it', flush=True)


def staged_file(root):
    files = [p for p in (root / 'native-loader/staging').rglob('*') if p.is_file()]
    return files[-1] if files else None


def staged_folder(root):
    file = staged_file(root)
    return file.parent if file else None


def retired_payload(root):
    """A file of a runtime's own folder that the journal lists for deletion: the folder goes after it."""
    journal = root / 'native-loader/state.json'
    listed = json.loads(journal.read_text(encoding='utf-8'))['retired'] if journal.exists() else []
    return next((root / f['path'] for f in listed if '/packages/' in f['path'] and (root / f['path']).exists()), None)


def kill_everywhere(host, scratch, before, command, *, links=0, no_links=False):
    """Kills `command` before each of its changes in turn; returns the number of changes. One recovery must then leave
    the old or the new state, at every change. A trial in which another program had a file open says nothing about the
    deployer and is repeated from the start; a defect of the deployer shows at the same change every time."""
    done, work = scratch / 'after', scratch / 'work'
    replicas = (scratch.parent / 'game', before, done, work)
    report, new_state = finished(host, command, before, done, replicas, no_links=no_links)
    check(len(report['link_steps']) == links, f"expected {links} link steps: {report}")
    changes = report['operations']
    old_state = snapshot(before, replicas)
    counters = {old_state.pop('<next>'), new_state.pop('<next>')}
    check(old_state != new_state, f'{command} changed nothing')
    n, said, deadline = 1, 0, time.monotonic() + PATIENCE
    while True:
        copy(before, work)
        code, report, err = host.run(command, work, kill=n, no_links=no_links)
        if code == KILLED:
            problem, held = recover_once(host, work, (old_state, new_state), counters, replicas)
        elif code == 0 and n > changes:
            break
        else:  # a run that finishes early left out a change, as it does for a file that another program has open
            problem, held = f'exit {code} {report} {err}', code == 0 or disturbed(report, err)
        if problem:
            check(held and time.monotonic() < deadline, f'{command} killed before change {n}: {problem}')
            if said != n:  # once a change: a defect that looks like this comes back until the deadline
                print(f'  {command} killed before change {n} once more, another program had a file open: {problem}', flush=True)
            said = n
            continue
        n, deadline = n + 1, time.monotonic() + PATIENCE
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

    deploy(host, game)
    version(game, scratch / 'src', a.gmapack, 2)
    upgrade = scratch / 'states' / 'upgrade'
    copy(game, upgrade)
    counts['upgrade linking a file'] = kill_everywhere(host, scratch / 'upgrade', upgrade, 'apply', links=1)
    counts['upgrade after a refused link'] = kill_everywhere(host, scratch / 'fallback', upgrade, 'apply',
                                                            links=1, no_links=True)

    deploy(host, game)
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

    for find, state, command in ((staged_file, fresh, 'apply'), (staged_folder, fresh, 'apply'),
                                 (retired_payload, upgraded, 'uninstall')):
        recover_beside_a_scanner(host, scratch / find.__name__, state, command, find)

    for name, n in counts.items():
        check(n >= 5, f'{name}: only {n} changes; the scenario is not doing what it should')
    remove(scratch)
    print('deploy_faults OK: ' + ', '.join(f'{name} {n} changes' for name, n in counts.items()))


if __name__ == '__main__':
    main()
