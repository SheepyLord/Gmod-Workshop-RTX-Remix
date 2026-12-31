"""Keeps the project's Workshop item up to date (ADR 0016). During development it builds the combined RTX
package here from the inputs in tools/workshop.json (packages/ holds them, ADR 0033, unpacked into
out/inputs/ by tools/inputs.py) and uploads it with GMod's gmpublish when its content changed; the git
hooks this script installs (--install-hooks) run that in the background after every commit or merge on
main and before every push of main, and also run Git LFS's own hook steps (ADR 0108). A run that finds
its inputs unchanged since the last upload stops at once; one whose build matches the uploaded content
(same digest) uploads nothing.

For a release a person starts GitHub's package workflow, which builds the package with every native
binary (ADR 0106, 0107); --from-ci then waits for that run of a commit, checks its .gma against the run's
hash report and uploads exactly that file. While the item holds that release, a hook run whose commit
has the release commit's packaging inputs uploads nothing (review R19, M1); the part folders' own READMEs
are not among them (ADR 0127).

Every upload's change note carries the update's changelog in full (ADR 0222): each CHANGELOG.md entry the
uploaded commit has that the item's last upload lacked, in Steam's markup and ASCII; what one note (8000
characters) cannot hold goes up in further notes with the same archive. See publish_workshop.py.md.
"""
from __future__ import annotations

import argparse
import concurrent.futures
import datetime as _dt
import hashlib
import json
import msvcrt
import os
import posixpath
import re
import shutil
import subprocess
import sys
import tempfile
import time
import unicodedata
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
sys.path.insert(1, str(REPO / 'tools' / 'lib'))
import courtesy  # noqa: E402

CONFIG_IN_REPO = 'tools/workshop.json'
CONFIG = REPO / CONFIG_IN_REPO
# Git runs a hook with the repository it hooks in GIT_DIR, GIT_INDEX_FILE and the like (githooks(5)).
# A part's source repository runs this script from its hooks, and every git call here would then read
# that repository instead of this one, down to where the log goes. Without them, git finds this
# repository from each call's working directory. The names are `git rev-parse --local-env-vars`.
GIT_LOCAL_ENV = ('GIT_ALTERNATE_OBJECT_DIRECTORIES', 'GIT_CONFIG', 'GIT_CONFIG_PARAMETERS', 'GIT_CONFIG_COUNT',
                 'GIT_OBJECT_DIRECTORY', 'GIT_DIR', 'GIT_WORK_TREE', 'GIT_IMPLICIT_WORK_TREE', 'GIT_GRAFT_FILE',
                 'GIT_INDEX_FILE', 'GIT_NO_REPLACE_OBJECTS', 'GIT_REPLACE_REF_BASE', 'GIT_PREFIX', 'GIT_SHALLOW_FILE',
                 'GIT_COMMON_DIR')
# How git reads pathspecs. NOT_IN_PACKAGE (below) needs git's own rules and magic: with
# GIT_LITERAL_PATHSPECS it would name no file and the part folders' READMEs would count again, with
# GIT_ICASE_PATHSPECS it would also leave out a part's readme.md, which a part may ship.
GIT_PATHSPEC_ENV = ('GIT_LITERAL_PATHSPECS', 'GIT_GLOB_PATHSPECS', 'GIT_NOGLOB_PATHSPECS', 'GIT_ICASE_PATHSPECS')
for _name in GIT_LOCAL_ENV + GIT_PATHSPEC_ENV:
    os.environ.pop(_name, None)


def shared_state() -> Path:
    """out\\workshop of the main checkout, whichever worktree runs this: every checkout then shares
    one record of what the item holds, and no worktree uploads the same content again."""
    done = subprocess.run(['git', 'rev-parse', '--git-common-dir'], cwd=REPO, capture_output=True, text=True)
    if done.returncode or not done.stdout.strip():
        return REPO / 'out' / 'workshop'
    common = Path(done.stdout.strip())
    return (common if common.is_absolute() else REPO / common).resolve().parent / 'out' / 'workshop'


STATE = shared_state()
# ADR 0362: while out\workshop\hold.json of the main checkout exists, nothing goes up (a dry run still builds), so a
# change merged into main can wait for the user's own test while other checkouts commit, merge and push.
HOLD_FILE = 'hold.json'
HOOK_MARKER = '# nl-workshop-hook'
BACKGROUND_FLAGS = 0x08000000 | 0x00000200  # CREATE_NO_WINDOW | CREATE_NEW_PROCESS_GROUP
# What goes into the item from this repository: a change here can change the package. packages/ holds
# every part's inputs (its LFS files are pointers in git, so the tree hash covers their content).
# companion_i18n.py builds the shipped i18n_data.lua (package_fixes.py imports it); package_fixes.py
# ships LICENSE and third_party/gmod/LICENSE as notices; .gitattributes sets the bytes a checkout
# gives some of these (/LICENSE, the guard).
REPO_INPUTS = ('companion', 'packages', 'tools/recipe_inputs.py', 'tools/loader_update_release.py', 'tools/inputs.py', 'tools/package_fixes.py', 'tools/package_runtime.py', 'tools/ci/classic_exports.py',
               'tools/package_workshop.py', 'tools/package_content.py', 'tools/package_layout.py', 'tools/pack_textures.py', 'tools/texpack', 'third_party/zstd', 'tools/windows_imports.py', 'tools/package_reshade.py', 'third_party/reshade',
               'tools/gmapack/gmapack.py', 'tools/workshop.json', 'tools/companion_i18n.py', 'LICENSE',
               'third_party/gmod/LICENSE', 'third_party/remix/LICENSE', '.gitattributes', 'glass/addon', 'third_party/jolt/LICENSE', 'fluid/addon',
               'fs_accel/addon', 'vr/addon', 'vr/input', 'third_party/openvr/LICENSE',
               'tools/package_sounds.py', 'tools/sound/clips.json')
# What in packages/ is about the parts, not in them (ADR 0127): packages/README.md and each part folder's
# own README.md, a name tools/inputs.py keeps for the folder itself (PART_DOCS), so no part has a file
# there, and no packager reads them. A change to them alone leaves the package as it was, so the release
# hold and the check for uncommitted inputs pass over them (SHIPPED_INPUTS). Git's glob magic keeps * in
# one folder: a README.md deeper in a part ships with its add-on and still counts, as do a part's LICENSE,
# COPYING and licenses/, which packagers ship (--add-to-addon). The fingerprint still covers them: it only
# decides whether a run looks further.
NOT_IN_PACKAGE = (':(exclude)packages/README.md', ':(exclude,glob)packages/*/README.md')
SHIPPED_INPUTS = (*REPO_INPUTS, *NOT_IN_PACKAGE)
BUILDERS = {'package_fixes': 'tools/package_fixes.py', 'package_runtime': 'tools/package_runtime.py',
            'package_content': 'tools/package_content.py', 'package_reshade': 'tools/package_reshade.py',
            'package_sounds': 'tools/package_sounds.py'}
# The package layouts package_workshop.py writes (tools/package_layout.py, ADR 0391): the first is the default.
LAYOUTS = ('native', 'vanilla')
LOCK_WAIT = 2 * 60 * 60
# One reviewed Steam build: its obsolete process-presence check can reject an initialized client
# when Steam's ActiveProcess PID is stale. The actual Steam API/auth/ownership checks stay intact.
COMPAT_PUBLISHER_SHA256 = 'fd999f4f90ff1b7e3e1f293574f90a3e18fa056b65a574901eb1f4f2be27107e'
COMPAT_STEAM_API_SHA256 = 'eb17909a76668cf9ae0b92a618a34a50f6c73d3a6787cb4dd8ce36a8b10bfb75'
COMPAT_PREFLIGHT_OFFSET = 0x758d
COMPAT_PREFLIGHT_BYTES = bytes.fromhex('ff15c5d1030084c0750c488d0d82e80300e8dd3c0000')
COMPAT_BRANCH_OFFSET = COMPAT_PREFLIGHT_OFFSET + 8
COMPAT_PREFLIGHT_ERROR = "Couldn't initialize Steam!\nMake sure it is running!"


class PublishError(Exception):
    pass


def repository_args(config: dict, repo: Path = REPO) -> list[str]:
    """Every relative path a part names that is a file or folder of this repository outside out/: what the packagers
    read from here. A destination inside an add-on (nlvr/input/...) is no path here and is passed over."""
    found = []
    for part in config['parts']:
        for text in [part.get('package', ''), *part.get('args', [])]:
            if not isinstance(text, str) or not text or text.startswith('-') or os.path.isabs(text) or '*' in text:
                continue
            rel = posixpath.normpath(text.replace('\\', '/'))
            if rel in ('.', 'out') or rel.startswith(('../', 'out/')):
                continue
            if (repo / rel).exists():
                found.append(rel)
    return found


def uncovered_inputs(config: dict, repo: Path = REPO) -> list[str]:
    """Review finding 15: repository paths a part reads that REPO_INPUTS does not cover. A change to one of them would
    neither change the fingerprint nor trip the check for uncommitted inputs (fs_accel/addon, vr/addon, vr/input and
    third_party/openvr/LICENSE were missing)."""
    return sorted({rel for rel in repository_args(config, repo)
                   if not any(rel == p or rel.startswith(p + '/') for p in REPO_INPUTS)})


def require_validated(summary: dict) -> None:
    """Review finding 30: a package the loader's own check (nlctl) did not read is not uploaded; without a built
    nlctl.exe the combine skipped that check and any manifest went up."""
    if not summary.get('validated_by'):
        raise PublishError('nlctl.exe did not check the package (none is built in this checkout): run '
                           'tools\\build.ps1 -Config Release here first; nothing uploaded')


def stamp() -> str:
    return _dt.datetime.now(_dt.timezone.utc).strftime('%Y%m%d%H%M%S')


def git(*args: str, cwd: Path = REPO) -> str:
    done = subprocess.run(['git', *args], cwd=cwd, capture_output=True, text=True, encoding='utf-8', errors='replace')
    if done.returncode:
        raise PublishError(f'git {" ".join(args)}: {done.stderr.strip()}')
    return done.stdout.strip()


# This machine's paths, which a tracked file may not hold (AGENTS.md rule 10): out\workshop\local.json of the main
# checkout, read by an upload. Only "gmpublish": since the PoC follows the public build (ADR 0422), the tracked path
# is no longer the reviewed gmpublish build the Steam preflight fallback accepts, which stays in the x86-64 copy.
LOCAL_CONFIG = 'local.json'
LOCAL_KEYS = ('gmpublish',)


def load_config(path: Path, local: Path | None = None) -> dict:
    config = json.loads(path.read_text(encoding='utf-8'))
    if local is not None and local.is_file():
        try:
            override = json.loads(local.read_text(encoding='utf-8'))
        except ValueError as error:
            raise PublishError(f'{local}: {error}') from None
        if not isinstance(override, dict):
            raise PublishError(f'{local}: not a JSON object')
        for key in LOCAL_KEYS:
            if isinstance(override.get(key), str) and override[key]:
                config[key] = override[key]
    for key in ('item', 'package', 'parts', 'gmpublish'):
        if key not in config:
            raise PublishError(f'{path}: "{key}" is missing')
    if not str(config['item']).isdigit():
        raise PublishError(f'{path}: "item" must be a Workshop item id')
    # ADR 0391: the archive's layout, "native" (layout 1, every released loader) unless the user switched the item.
    if config['package'].get('layout', LAYOUTS[0]) not in LAYOUTS:
        raise PublishError(f'{path}: "package.layout" must be one of {", ".join(LAYOUTS)}')
    for part in config['parts']:
        if ('package' in part) == ('build' in part):
            raise PublishError(f'{path}: each part needs exactly one of "package" and "build"')
        if 'build' in part and part['build'] not in BUILDERS:
            raise PublishError(f'{path}: unknown builder "{part["build"]}"')
    return config


# ---------------------------------------------------------------- fingerprint

def path_state(path: Path) -> object:
    """What identifies an input path's content cheaply: a git repository by its commit and changed
    files, a folder by every file's name, size and time, a file by its size and time."""
    if not path.exists():
        return None
    if path.is_dir() and (path / '.git').exists():
        return {'git': git('rev-parse', 'HEAD', cwd=path), 'dirty': git('status', '--porcelain', cwd=path)}
    if path.is_dir():
        entries = []
        for folder, dirs, files in os.walk(path):
            dirs[:] = sorted(d for d in dirs if d != '.git')
            for name in sorted(files):
                info = os.stat(os.path.join(folder, name))
                entries.append((os.path.relpath(os.path.join(folder, name), path), info.st_size, info.st_mtime_ns))
        return entries
    info = path.stat()
    return [info.st_size, info.st_mtime_ns]


def unpacked_input(text: str, repo: Path = REPO) -> bool:
    """A path under out/inputs: unpacked from packages/, whose git tree the fingerprint already holds."""
    path = Path(text) if os.path.isabs(text) else repo / text
    inputs_dir = os.path.normcase(os.path.abspath(repo / 'out' / 'inputs')) + os.sep
    return os.path.normcase(os.path.abspath(path)).startswith(inputs_dir)


def fingerprint(config: dict, repo: Path = REPO) -> str:
    """Changes whenever an input of the item may have changed: this repository's packaging inputs
    (their tree in HEAD and any uncommitted change) and every other path a part names. Paths under
    out/inputs are left out: they are derived from packages/, and depend on whether an unpack has run.
    NOT_IN_PACKAGE still counts here: a change to it only makes the run look further (ADR 0127)."""
    state: dict = {'config': config, 'repo': {}}
    # One question to git for all of them (54 programs before), with the answers it gave one by one.
    names = ''.join(f'HEAD:{rel}\n' for rel in REPO_INPUTS)
    trees = subprocess.run(['git', 'cat-file', '--batch-check=%(objectname)'], cwd=repo, input=names, capture_output=True,
                           text=True).stdout.splitlines()
    clean = not subprocess.run(['git', 'status', '--porcelain', '--', *REPO_INPUTS], cwd=repo, capture_output=True, text=True).stdout
    for rel, tree in zip(REPO_INPUTS, trees or [''] * len(REPO_INPUTS)):
        dirty = '' if clean else subprocess.run(['git', 'status', '--porcelain', '--', rel], cwd=repo, capture_output=True, text=True).stdout
        state['repo'][rel] = [f'HEAD:{rel}' if tree.endswith(' missing') else tree, dirty]
    state['parts'] = []
    for part in config['parts']:
        paths = [part['package']] if 'package' in part else [a for a in part.get('args', []) if os.path.isabs(a)]
        # Relative paths are relative to this repository, wherever the script runs from.
        state['parts'].append({p: path_state(Path(p) if os.path.isabs(p) else repo / p)
                               for p in paths if not unpacked_input(p, repo)})
    text = json.dumps(state, sort_keys=True, default=str)
    return hashlib.sha256(text.encode('utf-8')).hexdigest()


# ---------------------------------------------------------------- lock

def acquire_lock(path: Path, wait: float):
    """One publish at a time: an exclusive lock on the first byte of `path`, held through an open handle
    for the whole run. Windows lets go of it when the process ends, however it ends, so no lock is left
    behind, and no run can take a lock that is still being set up for a stale one. Waits up to `wait`
    seconds for a running publish to finish. Returns the handle for release_lock, or None."""
    path.parent.mkdir(parents=True, exist_ok=True)
    handle = open(path, 'a+b')  # never emptied or deleted: other runs may have it open
    deadline = time.monotonic() + wait
    while True:
        try:
            handle.seek(0)
            msvcrt.locking(handle.fileno(), msvcrt.LK_NBLCK, 1)
            return handle
        except OSError:
            if time.monotonic() >= deadline:
                handle.close()
                return None
            time.sleep(10)


def release_lock(handle) -> None:
    try:
        handle.seek(0)
        msvcrt.locking(handle.fileno(), msvcrt.LK_UNLCK, 1)
    finally:
        handle.close()


def held() -> dict | None:
    """The hold that keeps the item as it is (ADR 0362), or None. A hold file that cannot be read still holds."""
    path = STATE / HOLD_FILE
    if not path.exists():
        return None
    record = read_json(path)
    return record if isinstance(record, dict) else {'reason': 'a hold file that could not be read'}


def held_result(state: dict, hold: dict, log) -> dict:
    reason = str(hold.get('reason') or 'no reason given')
    log(f"held since {hold.get('since', '?')}: {reason}. Nothing built or uploaded; "
        '`python tools/publish_workshop.py --unhold` releases the hold')
    return {**state, 'result': 'held', 'reason': reason}


def checkout_at(commit: str, repo: Path = REPO) -> Path | None:
    """The working tree of this repository (this checkout first, then the others `git worktree list`
    names) that has `commit` checked out, or None. A push of main publishes from there: the pushed
    commit, not the branch of the worktree the push ran in."""
    want = git('rev-parse', '--verify', commit + '^{commit}', cwd=repo)
    if git('rev-parse', 'HEAD', cwd=repo) == want:
        return repo
    tree = None
    for line in git('worktree', 'list', '--porcelain', cwd=repo).splitlines():
        key, _, value = line.partition(' ')
        if key == 'worktree':
            tree = Path(value)
        elif key == 'HEAD' and value == want and tree is not None:
            return tree
    return None


# ---------------------------------------------------------------- build and upload

def read_json(path: Path) -> dict | None:
    try:
        return json.loads(path.read_text(encoding='utf-8'))
    except (OSError, ValueError):
        return None


def input_parts(config: dict) -> list[str]:
    """The packages/ parts the config reads: every out/inputs/<part>/... path a part names."""
    names = set()
    for part in config['parts']:
        for text in [part.get('package', ''), *part.get('args', [])]:
            segments = str(text).replace('\\', '/').split('/')
            if len(segments) > 2 and segments[0] == 'out' and segments[1] == 'inputs':
                names.add(segments[2])
    return sorted(names)


def build(config: dict, version: str, work: Path, log, dest: Path | None = None, overlay: Path | None = None,
          keep_packaged: tuple[str, ...] = (), recipe_reader: Path | None = None) -> dict:
    """Unpacks the packages/ parts the config reads into out/inputs/, builds the parts (runs the
    packagers for "build" parts) and combines them into one .gma in `dest` (default: this checkout's
    shared out/workshop). Relative paths in the config are relative to this repository. With an
    overlay, the native binaries come from that build folder (tools/inputs.py unpack, ADR 0106)."""
    import inputs  # tools/inputs.py, beside this script
    names = input_parts(config)
    if names:
        try:
            inputs.unpack(names, log=log, overlay=overlay, keep_packaged=keep_packaged)
        except inputs.InputsError as error:
            raise PublishError(f'unpacking packages/: {error}') from None
    def build_part(part: dict) -> Path:
        if 'package' in part:
            source = REPO / part['package']
            if not source.exists():
                raise PublishError(f'part {part.get("name")}: {source} does not exist')
            return source
        folder = work / part.get('name', part['build'])
        command = [sys.executable, str(REPO / BUILDERS[part['build']]), *part.get('args', []), '--out', str(folder), '--force', '--json']
        if recipe_reader and part['build'] == 'package_fixes' and '--render-recipes' in command:
            command += ['--nlctl', str(recipe_reader)]
        log(f'building part {part.get("name")}: {" ".join(command[1:])}')
        done = subprocess.run(command, cwd=REPO, capture_output=True, text=True, encoding='utf-8', errors='replace')
        if done.returncode:
            raise PublishError(f'part {part.get("name")}: {(done.stdout + done.stderr).strip()[-2000:]}')
        return folder

    with concurrent.futures.ThreadPoolExecutor(min(6, courtesy.jobs()[0])) as pool:   # each has a folder of its own
        parts = list(pool.map(build_part, config['parts']))
    package = config['package']
    gma = (dest or STATE) / f'{package["id"]}-{version.replace("+", "_")}.gma'
    gma.parent.mkdir(parents=True, exist_ok=True)
    command = [sys.executable, str(REPO / 'tools' / 'package_workshop.py'), *[a for p in parts for a in ('--part', str(p))],
               '--id', package['id'], '--version', version, '--title', package['title'], '--type', package.get('type', 'tool'),
               '--description', package.get('description', ''), '--gma', str(gma), '--force', '--json']
    if package.get('name'):
        command += ['--name', package['name']]
    for tag in package.get('tags', []):
        command += ['--tag', tag]
    if recipe_reader:
        command += ['--nlctl', str(recipe_reader)]
    if package.get('layout', LAYOUTS[0]) != LAYOUTS[0]:
        command += ['--layout', package['layout']]  # ADR 0391: the item switched to the layout vanilla GMod mounts
    if package.get('pack_textures'):
        command += ['--pack-textures', str(STATE / 'textures')]  # ADR 0750: the renderer reads them from archives
    log('combining: ' + ' '.join(str(a) for a in command[1:]))
    done = subprocess.run(command, cwd=REPO, capture_output=True, text=True, encoding='utf-8', errors='replace')
    if done.returncode:
        raise PublishError('combining: ' + (done.stdout + done.stderr).strip()[-2000:])
    summary = json.loads(done.stdout)
    for warning in summary.get('warnings', []):
        log('warning: ' + warning)
    return summary


# ADR 0723: the packages built from committed inputs and checked by nlctl, whichever checkout built them. A run whose
# inputs are the same takes that file instead of building it again: the one that was tried is the one that goes up.
FINISHED = 'finished.json'
FINISHED_KEPT = 5
DEV_VERSION = re.compile(r'0\.0\.0-dev\.(\d{14})\+')


def package_key(config: dict, repo: Path = REPO) -> str | None:
    """What a package is made of: the fingerprint of the tracked configuration (without this machine's gmpublish), or None
    while a packaging input has an uncommitted change."""
    if git('status', '--porcelain', '--', *SHIPPED_INPUTS, cwd=repo):
        return None
    tracked = load_config(repo / CONFIG_IN_REPO) if (repo / CONFIG_IN_REPO).is_file() else config
    if {k: v for k, v in tracked.items() if k != 'gmpublish'} != {k: v for k, v in config.items() if k != 'gmpublish'}:
        return None                  # another package than the item's
    return fingerprint(tracked, repo)


def remember_finished(key: str | None, summary: dict, repo: Path = REPO) -> None:
    if not key or not summary.get('validated_by') or not summary.get('gma') or not DEV_VERSION.match(summary.get('version', '')):
        return
    STATE.mkdir(parents=True, exist_ok=True)
    kept = [e for e in read_json(STATE / FINISHED) or []
            if e['summary']['gma'] != summary['gma'] and Path(e['summary']['gma']).is_file()]
    kept.append({'key': key, 'commit_sha': git('rev-parse', 'HEAD', cwd=repo), 'summary': summary})
    temporary = STATE / (FINISHED + '.tmp')
    temporary.write_text(json.dumps(kept[-FINISHED_KEPT:], indent=1), encoding='utf-8')
    os.replace(temporary, STATE / FINISHED)


def finished_package(key: str | None, log, newer_than: str = '') -> dict | None:
    """The summary of a package built from the same inputs before, if its file is still there byte for byte and its version
    is newer than the one the item has (the loader takes the newer of two)."""
    for entry in reversed(read_json(STATE / FINISHED) or []) if key else ():
        summary = entry.get('summary', {})
        gma, made, last = Path(summary.get('gma', '')), DEV_VERSION.match(summary.get('version', '')), DEV_VERSION.match(newer_than)
        if entry.get('key') != key or not made or (last and made[1] <= last[1]):
            continue
        if gma.is_file() and gma.stat().st_size == summary['gma_bytes'] and sha256_file(gma) == summary['gma_sha256']:
            log(f"built already from the same inputs ({summary['version']}, commit {entry['commit_sha'][:8]}), its bytes checked: {gma}")
            return summary
    return None


def bring(summary: dict, folder: Path) -> dict:
    """The same package in the folder somebody asked for: another name for its file, or a copy on another volume."""
    source = Path(summary['gma'])
    target = folder / source.name
    if not target.exists():
        folder.mkdir(parents=True, exist_ok=True)
        try:
            os.link(source, target)
        except OSError:
            shutil.copyfile(source, target)
    elif not os.path.samefile(source, target) and sha256_file(target) != summary['gma_sha256']:
        raise PublishError(f'{target} exists and is another file: remove it, or build with --fresh')
    return {**summary, 'gma': str(target)}


def steam_running() -> bool:
    out = subprocess.run(['tasklist', '/FI', 'IMAGENAME eq steam.exe', '/FO', 'CSV', '/NH'], capture_output=True, text=True).stdout
    return 'steam.exe' in out.lower()


def steam_api_ready(api: Path, root: Path) -> bool:
    """Read-only client initialization probe in a child; keep Steam's diagnostic identifiers private.
    It neither uploads nor changes Steam settings. gmpublish still performs its own initialization.
    """
    probe = ('import ctypes,sys; '
             'api=ctypes.CDLL(sys.argv[1]); '
             'api.SteamAPI_InitFlat.argtypes=[ctypes.c_char_p]; '
             'api.SteamAPI_InitFlat.restype=ctypes.c_int; '
             'error=ctypes.create_string_buffer(1024); '
             'result=api.SteamAPI_InitFlat(error); '
             'api.SteamAPI_Shutdown() if result == 0 else None; '
             'sys.exit(0 if result == 0 else 1)')
    env = dict(os.environ, SteamAppId='4000')
    try:
        done = subprocess.run([sys.executable, '-c', probe, str(api.resolve())], cwd=root, env=env,
                              capture_output=True, stdin=subprocess.DEVNULL, timeout=30)
    except (OSError, subprocess.TimeoutExpired):
        return False
    return done.returncode == 0


def compatibility_publisher(tool: Path, root: Path, folder: Path) -> Path:
    """Make an isolated, exact-build copy that skips only the stale process-presence veto."""
    original = tool.read_bytes()
    if hashlib.sha256(original).hexdigest() != COMPAT_PUBLISHER_SHA256:
        raise PublishError('Steam preflight fallback refused: unreviewed gmpublish build')
    if original[COMPAT_PREFLIGHT_OFFSET:COMPAT_PREFLIGHT_OFFSET + len(COMPAT_PREFLIGHT_BYTES)] != COMPAT_PREFLIGHT_BYTES:
        raise PublishError('Steam preflight fallback refused: publisher code does not match')
    api = tool.with_name('steam_api64.dll')
    dependency = api.read_bytes()
    if hashlib.sha256(dependency).hexdigest() != COMPAT_STEAM_API_SHA256:
        raise PublishError('Steam preflight fallback refused: unreviewed Steam API build')
    copied_api = folder / 'steam_api64.dll'
    copied_api.write_bytes(dependency)
    if not steam_api_ready(copied_api, root):
        raise PublishError('Steam API initialization failed; preflight fallback refused')
    patched = bytearray(original)
    # JNZ +0x0c -> JMP +0x0c, past this one error only. The next instruction calls real API init.
    patched[COMPAT_BRANCH_OFFSET] = 0xeb
    copy = folder / 'gmpublish.exe'
    copy.write_bytes(patched)
    return copy


def upload(config: dict, gma: Path, changes: str, log) -> str:
    """gmpublish update of the item with the new archive. gmpublish needs Steam running, logged in to
    the item's owner, and a steam_appid.txt in its working folder (the game root)."""
    tool = Path(config['gmpublish'])
    if not tool.is_file():
        raise PublishError(f'gmpublish not found: {tool}')
    if not steam_running():
        raise PublishError('Steam is not running; the next commit or push of main tries again')
    returncode, output = run_gmpublish(tool, ['update', '-id', str(config['item']), '-addon', str(gma),
                                              '-changes', changes], log)
    if returncode or 'Success!' not in output:
        raise PublishError(f'gmpublish failed (exit {returncode})')
    return output


def run_gmpublish(tool: Path, arguments: list[str], log) -> tuple[int, str]:
    """Run gmpublish with `arguments` from its game root and return its exit code and output. When the only failure is
    the reviewed build's obsolete process-presence check (Steam's stale ActiveProcess pid), retry once with the
    reviewed publisher copy (ADR 0058), so no upload depends on that registry value. The RTX item's upload and the
    content packs' pack_publish.py share it (ADR 0657)."""
    root = tool.parents[2] if tool.parent.name.lower() == 'win64' else tool.parents[1]
    command = [str(tool), *arguments]
    log('uploading: ' + ' '.join(command[1:]))
    done = subprocess.run(command, cwd=root, capture_output=True, text=True, encoding='utf-8', errors='replace',
                          stdin=subprocess.DEVNULL, timeout=4 * 60 * 60)
    output = (done.stdout + done.stderr).strip()
    log(output[-3000:])
    # Match the early process-presence error exactly. Later init/login/ownership/network failures
    # are not eligible. No Steam/depot files or registry values are changed by this fallback.
    if 'Success!' not in output and output.replace('\r\n', '\n').endswith(COMPAT_PREFLIGHT_ERROR):
        scratch = (REPO / 'out' / 'tmp').resolve()
        if not scratch.is_relative_to(REPO.resolve() / 'out'):
            raise PublishError('Steam preflight fallback scratch path leaves repository out/')
        scratch.mkdir(parents=True, exist_ok=True)
        # The copy may still be held for a moment after it exits (Windows, a virus scanner). A folder
        # that cannot be removed must not turn an upload that succeeded into an error: published.json
        # would not be written and the next hook run would upload again.
        with tempfile.TemporaryDirectory(prefix='gmpublish-preflight-', dir=scratch, ignore_cleanup_errors=True) as temporary:
            folder = Path(temporary).resolve()
            if not folder.is_relative_to(scratch):
                raise PublishError('Steam preflight fallback directory leaves its scratch root')
            retry_tool = compatibility_publisher(tool, root, folder)
            log('Steam API initialization succeeded; retrying the reviewed publisher copy with only '
                'its obsolete process-presence veto skipped (Steam authentication remains unchanged)')
            command[0] = str(retry_tool)
            done = subprocess.run(command, cwd=root, capture_output=True, text=True, encoding='utf-8', errors='replace',
                                  stdin=subprocess.DEVNULL, timeout=4 * 60 * 60)
            output = (done.stdout + done.stderr).strip()
            log(output[-3000:])
        if Path(temporary).exists():
            log(f'{temporary} could not be removed yet; it is left in out/tmp')
    return done.returncode, output


def same_inputs(commit: str, repo: Path = REPO) -> bool | None:
    """Whether `commit` has the packaging inputs that HEAD has (SHIPPED_INPUTS: REPO_INPUTS without the
    part folders' own READMEs, ADR 0127): True or False, or None when git cannot tell (the commit is not
    in this clone)."""
    done = subprocess.run(['git', 'diff', '--quiet', '--no-ext-diff', '--no-textconv', commit, 'HEAD', '--', *SHIPPED_INPUTS],
                          cwd=repo, capture_output=True, text=True, encoding='utf-8', errors='replace')
    return {0: True, 1: False}.get(done.returncode)


def ahead_of_this_checkout(published: dict, config: dict, repo: Path = REPO) -> str | None:
    """The commit of the item's last upload when HEAD does not contain it, else None (also when the record names no
    commit, or one this clone lacks). A build of such a HEAD takes away what that commit gave the players: the main
    checkout was found 235 commits behind the item, and any commit made there would have started one (2026-12-21)."""
    last = published.get('commit_sha')
    if published.get('item') != str(config['item']) or not last:
        return None
    done = subprocess.run(['git', 'merge-base', '--is-ancestor', last, 'HEAD'], cwd=repo, capture_output=True)
    return last if done.returncode == 1 else None


def holds_this_release(published: dict, config: dict, log, repo: Path = REPO) -> bool:
    """Whether the item holds a release built on GitHub (--from-ci) from a commit whose packaging inputs
    HEAD still has, with the configuration this run uses (review R19, M1). Then a build here would only
    replace that release with a development build of the same sources: the stored binaries, where the
    release's were built on GitHub (ADR 0106, 0108). The record names the release commit in full; one
    written before R19 does not, and is never taken for this one. The part folders' own READMEs are not
    compared: no packager reads them (NOT_IN_PACKAGE, ADR 0127)."""
    release = published.get('commit_sha')
    if published.get('source') != 'github' or published.get('item') != str(config['item']) or not release:
        return False
    same = same_inputs(release, repo)
    if same is None:
        log(f'the item holds the release built on GitHub from {release[:8]}, which this clone does not have: '
            'building here as usual')
        return False
    if not same:
        return False
    # The configuration is a packaging input (tools/workshop.json); --config may name another one.
    released = subprocess.run(['git', 'show', f'{release}:{CONFIG_IN_REPO}'], cwd=repo,
                              capture_output=True, text=True, encoding='utf-8', errors='replace')
    try:
        return released.returncode == 0 and json.loads(released.stdout) == config
    except ValueError:
        return False


# ---------------------------------------------------------------- change notes (ADR 0222)

CHANGELOG_IN_REPO = 'CHANGELOG.md'
CHANGELOG_URL = 'https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/blob/main/CHANGELOG.md'
# Steam keeps an update's change note to 8000 characters (k_cchPublishedDocumentChangeDescriptionMax in the
# Steamworks SDK). The notes are ASCII, so characters are bytes; the margin is for Steam's own escaping.
NOTE_LIMIT = 7800
# An update whose changelog needs more notes than this posts that many and points to the rest on GitHub: a record
# that went missing (a diff against a commit from long ago) must not post dozens of updates.
MAX_NOTES = 8
# gmpublish reads its command line in the system's ANSI code page (GetCommandLineA), so anything else would arrive
# as question marks or mojibake: the notes are ASCII, these characters as their nearest ASCII spelling.
ASCII_FOR = {'–': '-', '—': ' - ', '−': '-', '‐': '-', '‑': '-', '‘': "'", '’': "'",
             '“': '"', '”': '"', '…': '...', '→': '->', '←': '<-', '↔': '<->',
             '⇒': '=>', '×': 'x', '°': ' deg', '≈': '~', '≤': '<=', '≥': '>=',
             '≠': '!=', '±': '+/-', 'µ': 'u', 'μ': 'u', ' ': ' ', ' ': ' ', ' ': ' ',
             '•': '-', '·': '-', '′': "'", '″': '"', '½': '1/2', '¼': '1/4',
             '¾': '3/4', '²': '2', '³': '3', '™': '(TM)', '©': '(c)', '®': '(R)',
             '✓': 'yes', '✗': 'no', 'ß': 'ss'}
MARKDOWN_LINK = re.compile(r'\[([^\]\n]+)\]\(([^)\s]+)\)')
LIST_MARKER = re.compile(r'([-*+]|\d+\.)\s+')


def changelog_entries(text: str) -> list[dict]:
    """The entries of a CHANGELOG.md's [Unreleased] section, in order: each top-level bullet (or paragraph) with its
    wrapped and nested lines, and the ### heading it stands under (None above the first)."""
    entries, heading, current, inside = [], None, None, False
    for line in text.splitlines():
        if line.startswith('## '):
            if inside:
                break
            inside = line[3:].strip().lower().startswith('[unreleased]')
            continue
        if not inside:
            continue
        if line.startswith('#'):
            heading, current = line.lstrip('#').strip(), None
        elif not line.strip():
            current = None
        elif line[0] in ' \t' and current is not None:
            current['lines'].append(line)
        else:
            current = {'heading': heading, 'lines': [line]}
            entries.append(current)
    return entries


def entry_key(entry: dict) -> str:
    return ' '.join(line.strip() for line in entry['lines'])


def new_entries(old: str, new: str) -> list[dict]:
    """The entries of `new`'s [Unreleased] section that `old`'s lacks word for word: added or reworded ones."""
    seen = {entry_key(entry) for entry in changelog_entries(old)}
    return [entry for entry in changelog_entries(new) if entry_key(entry) not in seen]


def ascii_text(text: str) -> str:
    text = ''.join(ASCII_FOR.get(char, char) for char in text)
    return unicodedata.normalize('NFKD', text).encode('ascii', 'ignore').decode('ascii')


def steam_text(text: str) -> str:
    """One line of the changelog's Markdown in Steam's markup: links to the web keep their address ([url]), links
    into the repository their text, bold stays bold, code marks go; then ASCII."""
    def link(match):
        label, target = match.group(1), match.group(2)
        return f'[url={target}]{label}[/url]' if re.match(r'https?://', target) else label
    text = MARKDOWN_LINK.sub(link, text)
    text = re.sub(r'\*\*(.+?)\*\*', r'[b]\1[/b]', text)
    return ascii_text(text.replace('`', ''))


def entry_markup(entry: dict) -> str:
    """An entry in full: its bullet's wrapped lines as one line, each nested bullet on a line of its own."""
    lines = []
    for raw in entry['lines']:
        text, indented = raw.strip(), raw[:1] in ' \t'
        marker = LIST_MARKER.match(text)
        if not lines or not indented:
            lines.append('- ' + text[marker.end():] if marker and marker.group(1) in '-*+' else text)
        elif marker:
            lines.append('    ' + ('- ' + text[marker.end():] if marker.group(1) in '-*+' else text))
        else:
            lines[-1] += ' ' + text
    return '\n'.join(steam_text(line) for line in lines)


def split_block(block: str, budget: int) -> list[str]:
    """A block longer than one note, cut after sentences (or, failing that, anywhere) into pieces of at most `budget`."""
    pieces, current = [], ''
    for sentence in re.split(r'(?<=[.;:!?])\s+', block):
        while len(sentence) > budget:
            if current:
                pieces.append(current)
                current = ''
            pieces.append(sentence[:budget])
            sentence = sentence[budget:]
        if current and len(current) + 1 + len(sentence) > budget:
            pieces.append(current)
            current = ''
        current = f'{current} {sentence}' if current else sentence
    if current:
        pieces.append(current)
    return pieces


def change_notes(header: str, entries: list[dict], limit: int = NOTE_LIMIT, max_notes: int = MAX_NOTES) -> list[str]:
    """The change notes of one upload (ADR 0222): the header, then every changelog entry of the update in full, in
    Steam's markup and ASCII. What one note cannot hold goes on in the next ('part 2 of 3'), each within `limit`; an
    entry's ### heading stays with it. More than `max_notes` notes end with a pointer to the rest on GitHub."""
    header = ascii_text(header)
    if not entries:
        return [header]
    tag = header.split(' ', 1)[0]
    # The first note opens with the header, the others with the version; either may take the part label.
    reserve = len(header) + len(f' (changelog, part {max_notes} of {max_notes})') + 2
    budget = max(200, limit - reserve)
    blocks, heading = [], None
    for entry in entries:
        block = entry_markup(entry)
        if entry['heading'] and entry['heading'] != heading:
            block = f'[b]{steam_text(entry["heading"])}[/b]\n{block}'
        heading = entry['heading']
        blocks.extend(split_block(block, budget) if len(block) > budget else [block])
    bodies, current = [], ''
    for block in blocks:
        if current and len(current) + 2 + len(block) > budget:
            bodies.append(current)
            current = ''
        current = f'{current}\n\n{block}' if current else block
    bodies.append(current)
    if len(bodies) > max_notes:
        rest = len(bodies) - (max_notes - 1)
        bodies = bodies[:max_notes - 1] + [f'The changelog of this update goes on for {rest} more notes: '
                                           f'[url={CHANGELOG_URL}]CHANGELOG.md[/url]']
    if len(bodies) == 1:
        return [f'{header}\n\n{bodies[0]}']
    return [f'{header if index == 0 else tag} (changelog, part {index + 1} of {len(bodies)})\n\n{body}'
            for index, body in enumerate(bodies)]


def changelog_at(commit: str, repo: Path = REPO) -> str | None:
    done = subprocess.run(['git', 'show', f'{commit}:{CHANGELOG_IN_REPO}'], cwd=repo, capture_output=True,
                          text=True, encoding='utf-8', errors='replace')
    return done.stdout if done.returncode == 0 else None


def update_entries(published: dict, config: dict, commit: str, repo: Path = REPO, log=lambda text: None) -> list[dict]:
    """The changelog of an update (ADR 0222): the entries `commit`'s CHANGELOG.md has that the commit of the item's
    last upload lacked. Without a usable record (another item, a commit this clone lacks), the entries `commit` added
    over its first parent."""
    new = changelog_at(commit, repo) or ''
    base = published.get('commit_sha') if published.get('item') == str(config['item']) else None
    old = changelog_at(base, repo) if base else None
    if old is None:
        log(f'no changelog of the last upload{" (" + base[:8] + ")" if base else ""}: the change notes hold what '
            f'{commit[:8]} added over its parent')
        old = changelog_at(f'{commit}^', repo) or ''
    return new_entries(old, new)


def post_further_notes(config: dict, gma: Path, notes: list[str], log) -> int:
    """Steam keeps one note per update, so each note after the first goes up with the same archive again; Steam
    uploads only changed chunks, so that costs the time to read the archive. Returns the notes posted in all."""
    for index, note in enumerate(notes[1:], 2):
        try:
            upload(config, gma, note, log)
        except PublishError as error:
            log(f'change note {index} of {len(notes)} not posted: {error}')
            return index - 1
    return len(notes)


def publish(config: dict, args, log, repo: Path = REPO) -> dict:
    """The development build (ADR 0108). `repo` is the checkout whose packaging inputs are compared and
    fingerprinted: this one, except in tests."""
    STATE.mkdir(parents=True, exist_ok=True)
    published_file = STATE / 'published.json'
    published = read_json(published_file) or {}
    print_state = {'item': str(config['item'])}
    hold = held()
    if hold is not None and not args.dry_run:
        return held_result(print_state, hold, log)
    if getattr(args, 'commit', None):
        want, have = git('rev-parse', '--verify', args.commit + '^{commit}', cwd=repo), git('rev-parse', 'HEAD', cwd=repo)
        if want != have:
            raise PublishError(f'this checkout is at {have[:8]}, not at {want[:8]} as asked: nothing published')
    newer = ahead_of_this_checkout(published, config, repo)
    if newer and not (args.force or args.dry_run):
        raise PublishError(f'the item was built from {newer[:8]}, which this checkout does not contain: its package would '
                           'take those changes away from the players. Bring the checkout up to date; --force uploads it anyway')
    head, head_sha = git('log', '-1', '--format=%h %s', cwd=repo), git('rev-parse', 'HEAD', cwd=repo)
    uncovered = uncovered_inputs(config, repo)
    if uncovered:
        raise PublishError('parts read repository paths the publish inputs do not cover (REPO_INPUTS): ' + ', '.join(uncovered))
    # An uncommitted edit of a part folder's README would not go into the item (ADR 0127).
    dirty = git('status', '--porcelain', '--', *SHIPPED_INPUTS, cwd=repo)
    if dirty and not (args.dry_run or args.allow_dirty):
        raise PublishError('uncommitted changes in the packaging inputs would go into the item:\n' + dirty)
    print_state['fingerprint'] = current = fingerprint(config, repo)
    if not args.force and published.get('item') == str(config['item']) and published.get('fingerprint') == current:
        log('inputs unchanged since the last upload: nothing to do')
        return {**print_state, 'result': 'unchanged-inputs', 'version': published.get('version')}
    # Review R19, M1: after a release (--from-ci) the record had no fingerprint, so the next commit, merge
    # or push of main built here and uploaded a development build over the release. While the release's
    # commit has the packaging inputs HEAD has (and none has an uncommitted change), it stays; the
    # fingerprint is recorded, so the next runs stop at the check above until an input changes. Neither
    # comparison counts the part folders' own READMEs (ADR 0127): a commit of only those ended the hold.
    if not args.force and not dirty and holds_this_release(published, config, log, repo):
        log(f"the item holds the release built on GitHub from {published['commit_sha'][:8]}, whose packaging "
            'inputs HEAD has: nothing to upload')
        published['fingerprint'] = current
        published_file.write_text(json.dumps(published, indent=1), encoding='utf-8')
        return {**print_state, 'result': 'unchanged-inputs', 'version': published.get('version')}
    key = package_key(config, repo)
    summary = None if args.force else finished_package(key, log, published.get('version', ''))
    version = summary['version'] if summary else f'0.0.0-dev.{stamp()}+{current[:8]}'
    if summary is None:
        work = STATE / 'work'
        shutil.rmtree(work, ignore_errors=True)
        work.mkdir(parents=True)
        try:
            summary = build(config, version, work, log)
        finally:
            shutil.rmtree(work, ignore_errors=True)
    # Review finding 29: what was built is what was checked. An edit, a checkout or a commit while the parts were built
    # changes the inputs; then nothing is recorded or uploaded.
    if (git('rev-parse', 'HEAD', cwd=repo) != head_sha or git('status', '--porcelain', '--', *SHIPPED_INPUTS, cwd=repo) != dirty
            or fingerprint(config, repo) != current):
        raise PublishError('the packaging inputs changed while the package was built: nothing recorded or uploaded')
    if not args.dry_run:
        require_validated(summary)
    remember_finished(key, summary, repo)
    gma = Path(summary['gma'])
    record = {'item': str(config['item']), 'fingerprint': current, 'digest': summary['digest'], 'version': version,
              'gma': str(gma), 'gma_bytes': summary['gma_bytes'], 'gma_sha256': summary['gma_sha256'], 'commit': head,
              'commit_sha': head_sha, 'reason': args.reason,
              'utc': _dt.datetime.now(_dt.timezone.utc).isoformat(timespec='seconds')}
    (STATE / 'build.json').write_text(json.dumps(record, indent=1), encoding='utf-8')
    for old in STATE.glob(f'{config["package"]["id"]}-*.gma'):
        if old != gma:
            old.unlink(missing_ok=True)  # keep only the newest build (about 1.4 GB each)
    if not args.force and published.get('item') == str(config['item']) and published.get('digest') == summary['digest']:
        log('the build matches the uploaded content: nothing to upload')
        published['fingerprint'] = current
        published_file.write_text(json.dumps(published, indent=1), encoding='utf-8')
        return {**print_state, 'result': 'unchanged-content', 'version': published.get('version'), 'digest': summary['digest']}
    # ADR 0222: the change notes carry the update's changelog in full, every entry since the last upload.
    notes = change_notes(f'{version} from {head}' + (f' ({args.reason})' if args.reason else ''),
                         update_entries(published, config, head_sha, repo, log))
    if args.dry_run:
        log(f'dry run: {gma} ({summary["gma_bytes"]} bytes) would be uploaded with {len(notes)} change note(s)')
        for index, note in enumerate(notes, 1):
            log(f'change note {index} of {len(notes)} ({len(note)} characters):\n{note}')
        return {**print_state, 'result': 'dry-run', 'version': version, 'digest': summary['digest'], 'gma': str(gma),
                'notes': len(notes)}
    upload(config, gma, notes[0], log)
    record['notes'] = len(notes)
    published_file.write_text(json.dumps(record, indent=1), encoding='utf-8')
    if len(notes) > 1:
        record['notes_posted'] = post_further_notes(config, gma, notes, log)
        published_file.write_text(json.dumps(record, indent=1), encoding='utf-8')
    return {**print_state, 'result': 'uploaded', 'version': version, 'digest': summary['digest'], 'gma': str(gma),
            'notes': len(notes)}


# ---------------------------------------------------------------- the package GitHub built (ADR 0106)

WORKFLOW = 'package.yml'
# A run a person started is listed within seconds. Only a person starts the workflow (ADR 0108), so none
# after this is an error: there is no release package to upload (review R19).
RUN_APPEARS = 5 * 60
RUN_FINISHES = 6 * 60 * 60
RUN_POLL = 60
# Every artifact expires two days after its run (ADR 0113): the workflows' retention-days, which a test
# keeps equal to this.
ARTIFACT_DAYS = 2
PACKAGE_ARTIFACTS = ('rtx-package-report', 'rtx-package')


def gh(*args: str) -> str:
    done = subprocess.run(['gh', *args], cwd=REPO, capture_output=True, text=True, encoding='utf-8', errors='replace',
                          stdin=subprocess.DEVNULL)
    if done.returncode:
        raise PublishError(f'gh {" ".join(args[:3])}: {(done.stderr or done.stdout).strip()[-800:]}')
    return done.stdout


def package_runs(sha: str) -> list[dict]:
    """The package workflow's runs of this commit, newest first."""
    data = json.loads(gh('api', f'repos/{{owner}}/{{repo}}/actions/workflows/{WORKFLOW}/runs?head_sha={sha}&per_page=20'))
    return sorted(data.get('workflow_runs', []), key=lambda run: run.get('run_number', 0), reverse=True)


def wait_for_run(sha: str, log, sleep=time.sleep, clock=time.monotonic) -> dict | None:
    """The newest package run of this commit once it has finished; None if no run appears."""
    start, said = clock(), None
    while True:
        runs = package_runs(sha)
        if runs and runs[0].get('status') == 'completed':
            return runs[0]
        if runs:
            state = f"package run {runs[0].get('html_url')}: {runs[0].get('status')}"
            if state != said:
                log(state)
                said = state
            if clock() - start > RUN_FINISHES:
                raise PublishError(f'the package run of {sha[:8]} did not finish in {RUN_FINISHES // 3600} hours')
        elif clock() - start > RUN_APPEARS:
            return None
        sleep(RUN_POLL)


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with open(path, 'rb') as handle:
        for block in iter(lambda: handle.read(1 << 22), b''):
            digest.update(block)
    return digest.hexdigest()


def check_artifacts(run_id: int) -> None:
    """Fails, naming the artifact, when the run no longer has its package or report: artifacts expire
    ARTIFACT_DAYS days after their run (ADR 0113), and a newer package run deletes the older packages.
    Asked before anything is downloaded, so the previous download stays."""
    data = json.loads(gh('api', f'repos/{{owner}}/{{repo}}/actions/runs/{run_id}/artifacts?per_page=100'))
    found = {artifact.get('name'): artifact for artifact in data.get('artifacts', [])}
    for name in PACKAGE_ARTIFACTS:
        artifact = found.get(name)
        if artifact is None or artifact.get('expired'):
            why = f"expired {artifact.get('expires_at', '')}".strip() if artifact else 'missing or deleted'
            raise PublishError(f'run {run_id}: its {name} artifact is gone ({why}). Artifacts are kept {ARTIFACT_DAYS} '
                               'days (ADR 0113), and a newer package run deletes the older packages: nothing '
                               'uploaded. Start the package workflow for this commit again (Actions > Build the RTX '
                               'package > Run workflow), then run this again')


def download_package(run_id: int, dest: Path, log) -> tuple[Path, dict, dict]:
    """The run's package and its report (artifacts rtx-package and rtx-package-report), with the .gma
    checked against the report's size and SHA-256."""
    check_artifacts(run_id)
    shutil.rmtree(dest, ignore_errors=True)  # only the newest download is kept (about 1.8 GB)
    dest.mkdir(parents=True)
    gh('run', 'download', str(run_id), '-n', 'rtx-package-report', '-D', str(dest / 'report'))
    report = json.loads((dest / 'report' / 'package-report.json').read_text(encoding='utf-8'))
    summary = read_json(dest / 'report' / 'package-summary.json') or {}
    log(f"downloading {report['gma']['name']} ({report['gma']['bytes']:,} bytes) from run {run_id}")
    gh('run', 'download', str(run_id), '-n', 'rtx-package', '-D', str(dest / 'package'))
    gmas = sorted((dest / 'package').glob('*.gma'))
    if len(gmas) != 1:
        raise PublishError(f'run {run_id}: expected one .gma in its rtx-package artifact, found {len(gmas)}')
    gma = gmas[0]
    if gma.name != report['gma']['name'] or gma.stat().st_size != report['gma']['bytes'] or sha256_file(gma) != report['gma']['sha256']:
        raise PublishError(f'run {run_id}: {gma.name} is not the package its report describes (name, size or SHA-256)')
    return gma, report, summary


def publish_from_ci(config: dict, args, log, repo: Path = REPO) -> dict:
    """Uploads the package the package workflow built for a commit (default HEAD): waits for that run,
    downloads its artifacts, checks the .gma's SHA-256 against the run's report, and uploads exactly that
    file. Without a successful run of the commit it uploads nothing and fails: only a person starts the
    workflow (ADR 0108), so a missing or cancelled run means there is no release package. `repo` is the
    checkout the commit is looked up in: this one, except in tests."""
    STATE.mkdir(parents=True, exist_ok=True)
    published_file = STATE / 'published.json'
    published = read_json(published_file) or {}
    sha = git('rev-parse', '--verify', (getattr(args, 'commit', None) or 'HEAD') + '^{commit}', cwd=repo)
    state = {'item': str(config['item']), 'commit': sha}
    hold = held()
    if hold is not None and not args.dry_run:
        return held_result(state, hold, log)
    run = wait_for_run(sha, log)
    if run is None:
        # Review R19: this was a success ("no-run") while pushes started the workflow (ADR 0106); since
        # ADR 0108 a missing run means nobody started it for this commit.
        raise PublishError(f'no run of the package workflow for {sha[:8]} appeared within {RUN_APPEARS // 60} minutes: '
                           'nothing uploaded. Start it for this commit (Actions > Build the RTX package > Run workflow), '
                           'then run this again')
    state['run'] = run.get('html_url')
    if run.get('conclusion') != 'success':
        raise PublishError(f"the package run {run.get('html_url')} ended {run.get('conclusion')}: nothing uploaded")
    if not args.force and published.get('item') == str(config['item']) and published.get('run_id') == run['id']:
        log('this run\'s package is the uploaded one: nothing to do')
        return {**state, 'result': 'unchanged', 'version': published.get('version')}
    gma, report, summary = download_package(run['id'], STATE / 'ci', log)
    version = summary.get('version') or gma.stem
    state.update(version=version, gma=str(gma), gma_sha256=report['gma']['sha256'])
    subject = git('log', '-1', '--format=%h %s', sha, cwd=repo)
    changes = (f'{version} built on GitHub from {subject} ({run.get("html_url")}); .gma SHA-256 {report["gma"]["sha256"]}'
               + (f' ({args.reason})' if args.reason else ''))
    # ADR 0222: the release's changelog in full, every entry since the item's last upload.
    notes = change_notes(changes, update_entries(published, config, sha, repo, log))
    state['notes'] = len(notes)
    if args.dry_run:
        log(f'dry run: {gma.name} ({report["gma"]["bytes"]:,} bytes, SHA-256 {report["gma"]["sha256"]}) would be uploaded '
            f'with {len(notes)} change note(s)')
        for index, note in enumerate(notes, 1):
            log(f'change note {index} of {len(notes)} ({len(note)} characters):\n{note}')
        return {**state, 'result': 'dry-run'}
    upload(config, gma, notes[0], log)
    # commit_sha, the release commit in full: the hook runs compare HEAD's packaging inputs with it
    # (holds_this_release; review R19, M1).
    record = {'item': str(config['item']), 'version': version, 'digest': summary.get('digest'), 'gma': str(gma),
              'gma_bytes': report['gma']['bytes'], 'gma_sha256': report['gma']['sha256'], 'commit': subject,
              'commit_sha': sha, 'source': 'github', 'run_id': run['id'], 'run_url': run.get('html_url'),
              'native_binaries': {key: report.get(key) for key in ('binaries', 'compiled', 'fetched', 'from_packages')},
              'reason': args.reason, 'utc': _dt.datetime.now(_dt.timezone.utc).isoformat(timespec='seconds'),
              'notes': len(notes)}
    published_file.write_text(json.dumps(record, indent=1), encoding='utf-8')
    if len(notes) > 1:
        record['notes_posted'] = post_further_notes(config, gma, notes, log)
        published_file.write_text(json.dumps(record, indent=1), encoding='utf-8')
    return {**state, 'result': 'uploaded'}


# ---------------------------------------------------------------- hooks

# packages/ keeps its binaries in Git LFS (ADR 0033). These hooks replace the ones `git lfs install`
# would write, so each runs Git LFS's step first: above all pre-push, which uploads the LFS files a
# push needs (without it GitHub would get pointers to content it does not have).
LFS_MISSING = ('printf >&2 "\\nThis repository keeps packages/ in Git LFS, and git-lfs is not on the path.\\n'
               'Install Git LFS (https://git-lfs.com) and run: python tools/publish_workshop.py --install-hooks\\n"')

# A main that lacks commits of origin/main would build an old package over the players' (the review of 2026-12-21). The
# script checks that too, but a checkout runs its own copy of it, and an old one has no such check. 128: no origin/main.
UP_TO_DATE = """git merge-base --is-ancestor refs/remotes/origin/main HEAD 2>/dev/null
if [ $? -eq 1 ]; then
  echo >&2 "This main lacks commits that origin/main has: the Workshop item is left as it is."
  exit 0
fi"""

POST_COMMIT = f"""#!/bin/sh
{HOOK_MARKER}: a commit on main updates the Workshop item in the background with a package built here
# (tools/publish_workshop.py; ADR 0108).
command -v git-lfs >/dev/null 2>&1 && git lfs post-commit "$@"
[ "$(git rev-parse --abbrev-ref HEAD)" = "main" ] || exit 0
{UP_TO_DATE}
python "$(git rev-parse --show-toplevel)/tools/publish_workshop.py" --background --commit "$(git rev-parse HEAD)" --reason "commit $(git rev-parse --short HEAD)" || true
exit 0
"""

POST_MERGE = f"""#!/bin/sh
{HOOK_MARKER}: a merge into main (how milestone branches land) updates the Workshop item too.
command -v git-lfs >/dev/null 2>&1 && git lfs post-merge "$@"
[ "$(git rev-parse --abbrev-ref HEAD)" = "main" ] || exit 0
{UP_TO_DATE}
python "$(git rev-parse --show-toplevel)/tools/publish_workshop.py" --background --commit "$(git rev-parse HEAD)" --reason "merge $(git rev-parse --short HEAD)" || true
exit 0
"""

POST_CHECKOUT = f"""#!/bin/sh
{HOOK_MARKER}: Git LFS's post-checkout step (packages/ keeps its binaries in Git LFS).
command -v git-lfs >/dev/null 2>&1 || exit 0
git lfs post-checkout "$@"
"""

PRE_PUSH = f"""#!/bin/sh
{HOOK_MARKER}: a push of main also brings the Workshop item up to date, in the background, with a
# package built here (ADR 0108). A release's package is built on GitHub only when a person starts it.
# Git LFS uploads the large files of packages/ first; without git-lfs the push stops.
command -v git-lfs >/dev/null 2>&1 || {{ {LFS_MISSING}; exit 2; }}
refs=$(cat)
if [ -n "$refs" ]; then
  printf '%s\\n' "$refs" | git lfs pre-push "$@" || exit $?
fi
printf '%s\\n' "$refs" | while read local_ref local_sha remote_ref remote_sha; do
  [ "$remote_ref" = "refs/heads/main" ] || continue
  case "$local_sha" in *[!0]*) ;; *) continue ;; esac  # all zeros: main is being deleted
  # The script builds in the checkout that has the pushed commit checked out, not necessarily this one.
  python "$(git rev-parse --show-toplevel)/tools/publish_workshop.py" --background --commit "$local_sha" --reason "push $(git rev-parse --short "$local_sha")" || true
done
exit 0
"""


HOOKS = (('post-commit', POST_COMMIT), ('post-merge', POST_MERGE), ('post-checkout', POST_CHECKOUT), ('pre-push', PRE_PUSH))


def hooks_folder(repo: Path = REPO) -> Path:
    common = Path(git('rev-parse', '--git-common-dir', cwd=repo))
    return (common if common.is_absolute() else repo / common) / 'hooks'


def install_hooks(force: bool, repo: Path = REPO) -> list[str]:
    folder = hooks_folder(repo)
    folder.mkdir(parents=True, exist_ok=True)
    written = []
    for name, text in HOOKS:
        target = folder / name
        if target.exists() and HOOK_MARKER not in target.read_text(encoding='utf-8', errors='replace') and not force:
            raise PublishError(f'{target} exists and is not ours; --force replaces it')
        target.write_bytes(text.encode('utf-8'))  # LF line endings: git runs hooks with sh
        written.append(str(target))
    return written


def uninstall_hooks(repo: Path = REPO, hooks=HOOKS) -> list[str]:
    removed = []
    for name, _ in hooks:
        target = hooks_folder(repo) / name
        if target.exists() and HOOK_MARKER in target.read_text(encoding='utf-8', errors='replace'):
            target.unlink()
            removed.append(str(target))
    return removed


# Until ADR 0033 the parts were built from the add-ons' own repositories, and these hooks in them
# (ADR 0024) republished the item after their commits. The parts now live in packages/; only the
# removal remains (--uninstall-source-hooks), and it removes only hooks with HOOK_MARKER.
SOURCE_HOOK_NAMES = ('post-commit', 'post-merge')


# ---------------------------------------------------------------- main

def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--config', type=Path, default=CONFIG, help='the item and its inputs (default tools/workshop.json)')
    parser.add_argument('--reason', default='', help='why this run happens (goes into the change notes)')
    parser.add_argument('--dry-run', action='store_true', help='build and compare, upload nothing')
    parser.add_argument('--force', action='store_true', help='build and upload even if nothing changed')
    parser.add_argument('--allow-dirty', action='store_true', help='publish although packaging inputs have uncommitted changes')
    parser.add_argument('--commit', metavar='SHA', help='publish this commit (what the hooks pass): a build in whichever '
                                                         'checkout has it checked out, nothing if none has; with --from-ci the '
                                                         'package GitHub built for it')
    parser.add_argument('--from-ci', action='store_true',
                        help="a release: upload the package a person's run of the package workflow built for the commit, "
                             "after checking it against the run's report (ADR 0106, 0108)")
    parser.add_argument('--show-notes', action='store_true',
                        help="print the change notes the next upload of this checkout's HEAD would post (ADR 0222), then stop")
    parser.add_argument('--background', action='store_true', help='run detached, logging to out/workshop/logs (what the hooks use)')
    parser.add_argument('--install-hooks', action='store_true', help='install the post-commit and pre-push hooks, then stop')
    parser.add_argument('--uninstall-hooks', action='store_true', help='remove this script\'s hooks, then stop')
    parser.add_argument('--force-hooks', action='store_true', help='with --install-hooks: replace hooks that are not ours')
    parser.add_argument('--hold', metavar='REASON',
                        help='keep the item as it is: no run uploads (dry runs still build) until --unhold (ADR 0362)')
    parser.add_argument('--unhold', action='store_true', help='release the hold; the next commit, merge or push publishes')
    parser.add_argument('--uninstall-source-hooks', action='append', default=[], type=Path, metavar='REPO',
                        help='remove the hooks ADR 0024 put in an add-on\'s git repository (repeatable), then stop')
    args = parser.parse_args(argv)
    try:
        if args.install_hooks:
            print('\n'.join(install_hooks(args.force_hooks)))
            return 0
        if args.uninstall_hooks:
            print('\n'.join(uninstall_hooks()) or 'no hooks of ours')
            return 0
        if args.uninstall_source_hooks:
            for source in args.uninstall_source_hooks:
                removed = uninstall_hooks(source, [(name, None) for name in SOURCE_HOOK_NAMES])
                print('\n'.join(removed) or f'no hooks of ours in {source}')
            return 0
        if args.hold is not None:
            STATE.mkdir(parents=True, exist_ok=True)
            record = {'reason': args.hold.strip() or 'no reason given',
                      'since': _dt.datetime.now(_dt.timezone.utc).isoformat(timespec='seconds')}
            (STATE / HOLD_FILE).write_text(json.dumps(record, indent=1), encoding='utf-8')
            print(f"publish_workshop: held ({record['reason']}); nothing goes up until --unhold")
            return 0
        if args.unhold:
            path = STATE / HOLD_FILE
            if path.exists():
                path.unlink()
                print('publish_workshop: hold released; the next commit, merge or push of main publishes as before')
            else:
                print('publish_workshop: there was no hold')
            return 0
        if args.show_notes:
            config = load_config(args.config)
            published = read_json(STATE / 'published.json') or {}
            head = git('log', '-1', '--format=%h %s')
            notes = change_notes(f'<version> from {head}', update_entries(published, config, git('rev-parse', 'HEAD'), REPO,
                                                                          lambda text: print(text, file=sys.stderr)))
            for index, note in enumerate(notes, 1):
                print(f'--- change note {index} of {len(notes)} ({len(note)} characters) ---\n{note}')
            return 0
        logs = STATE / 'logs'
        logs.mkdir(parents=True, exist_ok=True)
        if args.background:
            log_path = logs / f'publish-{stamp()}-{os.getpid()}.log'
            forward = [a for a in (argv if argv is not None else sys.argv[1:]) if a != '--background']
            with open(log_path, 'ab') as handle:
                # One hidden console that the run's children share. Without a console (DETACHED_PROCESS)
                # each console child opened its own window, a Windows Terminal tab that stayed (2026-10-31).
                subprocess.Popen([sys.executable, str(Path(__file__).resolve()), *forward], cwd=REPO, stdout=handle,
                                 stderr=subprocess.STDOUT, stdin=subprocess.DEVNULL,
                                 creationflags=BACKGROUND_FLAGS)
            print(f'publish_workshop: running in the background; log {log_path}')
            return 0
        def log(text: str) -> None:
            print(f'[{_dt.datetime.now().strftime("%H:%M:%S")}] {text}', flush=True)

        if args.commit and not args.from_ci:
            # A push of main from another worktree (R3-004): the build belongs to the checkout of the
            # pushed commit, with that checkout's own script and inputs.
            target = checkout_at(args.commit)
            if target is None:
                raise PublishError(f'no checkout has {args.commit[:8]} checked out, so the item was not updated; '
                                   'run tools/publish_workshop.py in a checkout of that commit')
            if os.path.normcase(os.path.abspath(target)) != os.path.normcase(str(REPO)):
                log(f'{target} has {args.commit[:8]} checked out: publishing from there')
                forward = argv if argv is not None else sys.argv[1:]
                return subprocess.run([sys.executable, str(Path(target) / 'tools' / 'publish_workshop.py'), *forward],
                                      cwd=target).returncode
        config = load_config(args.config, STATE / LOCAL_CONFIG)
        lock = acquire_lock(STATE / 'publish.lock', LOCK_WAIT)
        if lock is None:
            raise PublishError('another publish has held the lock for two hours')
        try:
            result = publish_from_ci(config, args, log) if args.from_ci else publish(config, args, log)
        finally:
            release_lock(lock)
    except (PublishError, OSError, subprocess.SubprocessError, ValueError) as error:
        print(f'publish_workshop: {error}', file=sys.stderr)
        return 1
    print(json.dumps(result, indent=1))
    return 0


if __name__ == '__main__':
    sys.exit(main())
