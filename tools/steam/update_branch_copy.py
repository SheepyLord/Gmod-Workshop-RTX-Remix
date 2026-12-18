"""Keeps a test copy of a Garry's Mod branch current with steamcmd (the dev branch's copy, ADR 0417).

update        one refresh: steamcmd's app_update of the branch into the copy while the shared test lock is held,
              the build's depot manifests kept beside it, the previous build's files the new one dropped removed,
              a record written
install-task  puts this tool beside steamcmd and registers a daily Windows scheduled task that runs `update`
remove-task   unregisters that task
status        prints the copy's record
"""
import argparse
import datetime as dt
import json
import os
import shutil
import subprocess
import sys
import time
import uuid
from pathlib import Path

HERE = Path(__file__).resolve().parent
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))
import steam_manifest  # noqa: E402
import vdf  # noqa: E402

APP_ID = '4000'
GAME_PROCESSES = ('gmod', 'gmod_win64')
RECORD_NAME = 'branch-copy.json'
LOG_NAME = 'branch-copy.log'
STEAMCMD_LOG_NAME = 'branch-copy-steamcmd.log'
MANIFESTS_DIR = 'manifests'
TOOL_FILES = ('update_branch_copy.py', 'steam_manifest.py', 'vdf.py')
CREATE_NO_WINDOW = 0x08000000
STEAMCMD_TIMEOUT = 3 * 3600

EXIT_OK, EXIT_FAILED, EXIT_USAGE, EXIT_BUSY, EXIT_LOGIN = 0, 1, 2, 3, 4

LOGIN_FAILURES = ('no cached credentials', 'login failure', 'invalid password', 'steam guard code',
                  'two-factor code', 'account logon denied', 'rate limit exceeded', 'expired login')


def now():
    return dt.datetime.now(dt.timezone.utc).isoformat(timespec='seconds')


def steamapps(root):
    return Path(root) / 'steamapps'


def log(root, message):
    line = f'{now()} {message}'
    print(line, flush=True)
    try:
        folder = steamapps(root)
        folder.mkdir(parents=True, exist_ok=True)
        with (folder / LOG_NAME).open('a', encoding='utf-8') as stream:
            stream.write(line + '\n')
    except OSError:
        pass


class Lock:
    """The shared test lock in the format of tools/vr_session.py's ExclusiveLock: a file created exclusively that holds
    its owner, removed only by that owner."""

    def __init__(self, path, task, wait):
        self.path, self.wait = Path(path), wait
        self.owner = json.dumps({'task': task, 'pid': os.getpid(), 'token': uuid.uuid4().hex, 'started': now()})

    def __enter__(self):
        self.path.parent.mkdir(parents=True, exist_ok=True)
        deadline = time.monotonic() + self.wait
        while True:
            try:
                with self.path.open('x', encoding='utf-8') as stream:
                    stream.write(self.owner)
                return self
            except FileExistsError:
                if time.monotonic() >= deadline:
                    raise TimeoutError(f'the lock stayed taken: {self.path}') from None
                time.sleep(3)

    def __exit__(self, *exc):
        try:
            if self.path.read_text(encoding='utf-8') == self.owner:
                self.path.unlink()
        except OSError:
            pass


def default_lock():
    """out/r10/poc.lock of the checkout this tool's repository belongs to (its main checkout), or None."""
    try:
        common = subprocess.run(['git', 'rev-parse', '--path-format=absolute', '--git-common-dir'], cwd=HERE,
                                capture_output=True, text=True, timeout=30, creationflags=CREATE_NO_WINDOW)
    except (OSError, subprocess.SubprocessError):
        return None
    if common.returncode != 0 or not common.stdout.strip():
        return None
    return Path(common.stdout.strip()).parent / 'out' / 'r10' / 'poc.lock'


def running_games(root):
    """Paths of running Garry's Mod processes started from this copy. A process list that cannot be read counts as
    a game running, so nothing changes under a game."""
    script = 'Get-Process -Name ' + ','.join(GAME_PROCESSES) + ' -ErrorAction SilentlyContinue | ForEach-Object { $_.Path }'
    try:
        result = subprocess.run(['powershell.exe', '-NoProfile', '-NonInteractive', '-Command', script],
                                capture_output=True, text=True, timeout=120, creationflags=CREATE_NO_WINDOW)
    except (OSError, subprocess.SubprocessError) as error:
        return [f'(the process list could not be read: {error})']
    base = os.path.normcase(str(Path(root).resolve())) + os.sep
    return [line.strip() for line in result.stdout.splitlines()
            if line.strip() and os.path.normcase(line.strip()).startswith(base)]


def _child(node, key):
    if not isinstance(node, dict):
        return None
    return next((value for name, value in node.items() if name.lower() == key.lower()), None)


def cached_accounts(steamcmd_dir):
    """The account names steamcmd keeps a login for (its config/config.vdf, Accounts)."""
    path = Path(steamcmd_dir) / 'config' / 'config.vdf'
    if not path.is_file():
        return []
    node = vdf.load(path)
    for key in ('InstallConfigStore', 'Software', 'Valve', 'Steam', 'Accounts'):
        node = _child(node, key)
    return sorted(node) if isinstance(node, dict) else []


def steamcmd_command(steamcmd, root, account, branch, validate=True):
    """steamcmd's arguments for one app_update of the branch into root. A .py path is a stand-in run with this
    Python (the tests)."""
    steamcmd = Path(steamcmd)
    head = [sys.executable, str(steamcmd)] if steamcmd.suffix.lower() == '.py' else [str(steamcmd)]
    command = head + ['+@ShutdownOnFailedCommand', '1', '+@NoPromptForPassword', '1',
                      '+force_install_dir', str(root), '+login', account, '+app_update', APP_ID]
    # The branch is always named, `public` too: without -beta, steamcmd installed the dev branch it remembered from
    # another copy's refresh into a folder that had no app manifest yet (the PoC, 2026-12-17).
    if branch:
        command += ['-beta', branch]
    if validate:
        command.append('validate')
    return command + ['+quit']


def steamcmd_outcome(output):
    """'ok' when steamcmd reports the app installed or already current, 'login' when the cached login failed,
    else 'failed'."""
    text = output.lower()
    if f"success! app '{APP_ID}'" in text:
        return 'ok'
    if any(failure in text for failure in LOGIN_FAILURES):
        return 'login'
    return 'failed'


def run_steamcmd(command, root, account):
    try:
        result = subprocess.run(command, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                timeout=STEAMCMD_TIMEOUT, creationflags=CREATE_NO_WINDOW)
        code, output = result.returncode, result.stdout.decode('utf-8', errors='replace')
    except subprocess.TimeoutExpired as error:
        code, output = -1, (error.stdout or b'').decode('utf-8', errors='replace') + '\n(timed out)\n'
    if account:
        output = output.replace(account, '<account>')
    try:
        with (steamapps(root) / STEAMCMD_LOG_NAME).open('a', encoding='utf-8') as stream:
            stream.write(f'===== {now()} exit {code}\n{output}\n')
    except OSError:
        pass
    return code, output


def app_state(root):
    """The copy's steamapps/appmanifest_4000.acf as build, depots, branch and state; None without one."""
    path = steamapps(root) / f'appmanifest_{APP_ID}.acf'
    if not path.is_file():
        return None
    state = _child(vdf.load(path), 'AppState') or {}
    depots = {depot: _child(info, 'manifest') for depot, info in (_child(state, 'InstalledDepots') or {}).items()
              if isinstance(info, dict)}
    branch = (_child(_child(state, 'UserConfig'), 'BetaKey') or _child(_child(state, 'MountedConfig'), 'BetaKey')
              or 'public')
    return {'buildid': _child(state, 'buildid'), 'state_flags': _child(state, 'StateFlags'), 'depots': depots,
            'branch': branch}


def keep_manifests(steamcmd_dir, root, depots):
    """Copies the build's depot manifests from steamcmd's depotcache to <copy>/steamapps/manifests: (kept, missing)."""
    target = steamapps(root) / MANIFESTS_DIR
    target.mkdir(parents=True, exist_ok=True)
    sources = (Path(steamcmd_dir) / 'depotcache', steamapps(root) / 'depotcache')
    kept, missing = [], []
    for depot, manifest in sorted(depots.items()):
        name = f'{depot}_{manifest}.manifest'
        dest = target / name
        if not dest.is_file():
            source = next((folder / name for folder in sources if (folder / name).is_file()), None)
            if source is None:
                missing.append(name)
                continue
            shutil.copy2(source, dest)
        kept.append(dest)
    return kept, missing


def obsolete_files(previous, current):
    """Files the previous build's depots listed and the current build's do not, compared without case."""
    current_paths = {entry.path.lower() for manifest in current for entry in manifest.files}
    found = {}
    for manifest in previous:
        for entry in manifest.files:
            if entry.is_dir or entry.is_userconfig or entry.sha1 is None:
                continue
            if entry.path.lower() not in current_paths:
                found[entry.path.lower()] = entry
    return [found[key] for key in sorted(found)]


def remove_obsolete(root, previous, current):
    """Removes the previous build's files the current one dropped, each only while its bytes are still the previous
    build's: (removed, kept because changed)."""
    removed, changed = [], []
    for entry in obsolete_files(previous, current):
        path = Path(root) / steam_manifest.safe_relpath(entry.path)
        if not path.is_file() or path.is_symlink():
            continue
        if steam_manifest.sha1_file(path) == entry.sha1:
            path.unlink()
            removed.append(entry.path)
        else:
            changed.append(entry.path)
    return removed, changed


def read_record(root):
    try:
        return json.loads((steamapps(root) / RECORD_NAME).read_text(encoding='utf-8'))
    except (OSError, ValueError):
        return {}


def write_record(root, record):
    path = steamapps(root) / RECORD_NAME
    temp = path.with_suffix('.tmp')
    temp.write_text(json.dumps(record, indent=2), encoding='utf-8')
    os.replace(temp, path)


def update(args):
    root, steamcmd = Path(args.root).resolve(), Path(args.steamcmd).resolve()
    if not root.is_dir() or not steamcmd.is_file():
        print(f'needs an existing copy folder and steamcmd: {root}, {steamcmd}', file=sys.stderr)
        return EXIT_USAGE
    lock_path = Path(args.lock) if args.lock else default_lock()
    if lock_path is None:
        print('no --lock given and no repository checkout found for out/r10/poc.lock', file=sys.stderr)
        return EXIT_USAGE
    games = running_games(root)
    if games:
        log(root, f'skipped: a game of this copy runs ({games[0]})')
        return EXIT_BUSY
    try:
        with Lock(lock_path, f'branch-copy-{args.branch}', args.lock_wait):
            games = running_games(root)
            if games:
                log(root, f'skipped: a game of this copy runs ({games[0]})')
                return EXIT_BUSY
            return _update_locked(args, root, steamcmd)
    except TimeoutError as error:
        log(root, f'skipped: {error}')
        return EXIT_BUSY


def _update_locked(args, root, steamcmd):
    accounts = [args.account] if args.account else cached_accounts(steamcmd.parent)
    if len(accounts) != 1:
        log(root, 'steamcmd has no single cached login: log it in once with "steamcmd.exe" then "login <account>"'
            ', or name the account with --account')
        return EXIT_LOGIN
    account = accounts[0]
    record = read_record(root)
    previous_paths = [Path(p) for p in (args.previous_manifest or record.get('manifests') or [])]
    before = app_state(root)
    log(root, f'refresh of the {args.branch} branch starts (build before: '
        f'{(before or {}).get("buildid") or record.get("buildid") or "unknown"})')
    command = steamcmd_command(steamcmd, root, account, args.branch, validate=not args.no_validate)
    outcome, code = 'failed', None
    for attempt in (1, 2):
        code, output = run_steamcmd(command, root, account)
        outcome = steamcmd_outcome(output)
        if outcome != 'failed' or code != 7:  # 7: steamcmd updated itself and restarts; run once more
            break
    if outcome == 'login':
        log(root, f'steamcmd could not log in with its cached login (exit {code}): log it in again')
        return EXIT_LOGIN
    state = app_state(root)
    if outcome != 'ok' or not state:
        log(root, f'steamcmd failed (exit {code}); see steamapps/{STEAMCMD_LOG_NAME}')
        return EXIT_FAILED
    if state['branch'] != args.branch:
        log(root, f'the copy is on branch {state["branch"]!r}, not {args.branch!r}')
        return EXIT_FAILED
    kept, missing = keep_manifests(steamcmd.parent, root, state['depots'])
    if missing:
        log(root, f'depot manifests not found in steamcmd\'s depotcache: {", ".join(missing)}')
        return EXIT_FAILED
    removed, changed = [], []
    current_names = {path.name.lower() for path in kept}
    previous_paths = [path for path in previous_paths if path.name.lower() not in current_names]
    if previous_paths:
        try:
            previous = [steam_manifest.parse_manifest(path) for path in previous_paths]
            current = [steam_manifest.parse_manifest(path) for path in kept]
            removed, changed = remove_obsolete(root, previous, current)
        except (OSError, ValueError) as error:
            log(root, f'the previous build\'s files were not checked: {error}')
    write_record(root, {
        'branch': state['branch'], 'buildid': state['buildid'], 'depots': state['depots'],
        'manifests': [str(path) for path in kept], 'updated': now(), 'steamcmd_exit': code,
        'previous_buildid': record.get('buildid') or (before or {}).get('buildid'),
        'removed_obsolete': len(removed), 'kept_changed': changed,
    })
    log(root, f'refreshed: build {state["buildid"]} ({", ".join(f"{d} {m}" for d, m in sorted(state["depots"].items()))})'
        f'; {len(removed)} file(s) of the previous build removed' + (f', {len(changed)} changed kept' if changed else ''))
    return EXIT_OK


def ps_quote(value):
    return "'" + str(value).replace("'", "''") + "'"


def task_name(branch):
    return f'GMod RTX {branch} branch copy refresh'


def task_script(name, executable, arguments, workdir, at, description):
    return '\n'.join([
        "$ErrorActionPreference = 'Stop'",
        f'$action = New-ScheduledTaskAction -Execute {ps_quote(executable)} -Argument {ps_quote(arguments)} '
        f'-WorkingDirectory {ps_quote(workdir)}',
        f'$trigger = New-ScheduledTaskTrigger -Daily -At {ps_quote(at)}',
        '$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -AllowStartIfOnBatteries '
        '-DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Hours 4) -MultipleInstances IgnoreNew',
        f'Register-ScheduledTask -TaskName {ps_quote(name)} -Action $action -Trigger $trigger -Settings $settings '
        f'-Description {ps_quote(description)} -Force | Out-Null',
        f'(Get-ScheduledTask -TaskName {ps_quote(name)}).State',
    ]) + '\n'


def run_powershell(script):
    result = subprocess.run(['powershell.exe', '-NoProfile', '-NonInteractive', '-Command', '-'], input=script,
                            capture_output=True, text=True, timeout=120, creationflags=CREATE_NO_WINDOW)
    return result.returncode, (result.stdout + result.stderr).strip()


def install_task(args):
    root, steamcmd = Path(args.root).resolve(), Path(args.steamcmd).resolve()
    lock_path = Path(args.lock).resolve() if args.lock else default_lock()
    if not root.is_dir() or not steamcmd.is_file() or lock_path is None:
        print('needs an existing copy folder, steamcmd and a lock path', file=sys.stderr)
        return EXIT_USAGE
    tool_dir = Path(args.tool_dir).resolve() if args.tool_dir else steamcmd.parent / 'branch-copy-tool'
    tool_dir.mkdir(parents=True, exist_ok=True)
    for name in TOOL_FILES:
        shutil.copy2(HERE / name, tool_dir / name)
    python = Path(sys.executable)
    windowless = python.with_name('pythonw.exe')
    executable = windowless if windowless.is_file() else python
    arguments = subprocess.list2cmdline(['-E', '-s', str(tool_dir / 'update_branch_copy.py'), 'update',
                                         '--root', str(root), '--branch', args.branch, '--steamcmd', str(steamcmd),
                                         '--lock', str(lock_path)])
    name = args.task_name or task_name(args.branch)
    description = (f"Keeps the {args.branch} branch's Garry's Mod test copy at {root} current with steamcmd "
                   f"(tools/steam/update_branch_copy.py, ADR 0417).")
    code, output = run_powershell(task_script(name, executable, arguments, tool_dir, args.time, description))
    print(output)
    if code != 0:
        return EXIT_FAILED
    print(f'registered "{name}": daily at {args.time}, runs {tool_dir / "update_branch_copy.py"}')
    return EXIT_OK


def remove_task(args):
    name = args.task_name or task_name(args.branch)
    code, output = run_powershell(f'Unregister-ScheduledTask -TaskName {ps_quote(name)} -Confirm:$false\n')
    print(output or f'removed "{name}"')
    return EXIT_OK if code == 0 else EXIT_FAILED


def status(args):
    record = read_record(Path(args.root))
    print(json.dumps(record, indent=2) if record else 'no record: the copy was never refreshed by this tool')
    return EXIT_OK if record else EXIT_FAILED


def parse_args(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest='command', required=True)

    def common(sub, steamcmd=True):
        sub.add_argument('--root', required=True, help='the test copy of the game')
        sub.add_argument('--branch', default='dev', help="Steam's branch name (default dev)")
        if steamcmd:
            sub.add_argument('--steamcmd', required=True, help='steamcmd.exe, logged in once by the user')
            sub.add_argument('--lock', help="the shared test lock (default: the main checkout's out/r10/poc.lock)")

    run = commands.add_parser('update', help='refresh the copy once')
    common(run)
    run.add_argument('--account', help="steamcmd's cached account (default: the one in its config)")
    run.add_argument('--lock-wait', type=int, default=7200, help='seconds to wait for the lock (default 7200)')
    run.add_argument('--previous-manifest', action='append', default=[],
                     help="the copy's current build's depot manifests, the first time (repeatable)")
    run.add_argument('--no-validate', action='store_true', help="skip steamcmd's validation of every file")
    install = commands.add_parser('install-task', help='register the daily scheduled task')
    common(install)
    install.add_argument('--time', default='06:00', help='the daily start time (default 06:00)')
    install.add_argument('--tool-dir', help='where the task runs this tool from (default: beside steamcmd)')
    install.add_argument('--task-name')
    remove = commands.add_parser('remove-task', help='unregister the daily scheduled task')
    remove.add_argument('--branch', default='dev')
    remove.add_argument('--task-name')
    show = commands.add_parser('status', help="print the copy's record")
    show.add_argument('--root', required=True)
    return parser.parse_args(argv)


def main(argv=None):
    args = parse_args(argv)
    return {'update': update, 'install-task': install_task, 'remove-task': remove_task, 'status': status}[args.command](args)


if __name__ == '__main__':
    sys.exit(main())
