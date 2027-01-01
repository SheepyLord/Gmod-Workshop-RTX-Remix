"""Tries changed files in a test copy without building a package: puts them over what the loader deployed there, so that
the next start keeps and loads them. For test copies only. See overlay.py.md.

  python tools/steam/overlay.py <copy> --branch [--root <checkout>]    every deployed file the branch changed
  python tools/steam/overlay.py <copy> <file>[=<deployed path>] ...    these files (no path needed when the name is unique),
                                                                       or <folder>=<deployed folder>
  python tools/steam/overlay.py <copy> --status | --undo

How: the loader compares each deployed file with its journal (native-loader/state.json) and with the package. The journal
gets the new file's hash, size and time, and the hold a rollback leaves ("hold": the packages it came from): while the plan
names exactly these packages the loader deploys nothing and starts what the journal has. Another package ends the hold and
puts every packaged file back.
"""
from __future__ import annotations

import argparse
import ctypes
import hashlib
import json
import lzma
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path

TOOLS = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(TOOLS), str(TOOLS / 'lib'), str(TOOLS / 'gmod_mcp')]
import courtesy  # noqa: E402
import remembered  # noqa: E402

KEPT = 'native-loader/overlay'                       # what was there before, and overlay.json, which says where it goes
NEVER = {'garrysmod_rtx_c', 'garrysmod_rtx_c_backups'}
SHIPPED = ('companion/nativeloader/', 'packages/', 'fluid/addon/', 'glass/addon/', 'fs_accel/addon/', 'vr/addon/', 'vr/input/')
# What a part's binaries are built from. The fixes' debug add-on lies there too and is shipped as it is (package_fixes.py).
SOURCES = re.compile(r'packages/(?!fixes/source/debug/addon/)[^/]+/source/')
EPOCH = 116444736000000000                           # 1970 in FILETIME's units of 100 ns since 1601


class OverlayError(Exception):
    pass


def refusal(root: Path) -> str | None:
    """Why this folder may not be changed: the check of the game tools (mcp_copies.py), and the user's other folders."""
    import mcp_copies
    if NEVER & {part.lower() for path in (root, root.resolve()) for part in path.parts}:
        return f'{root} is not a test copy'
    return mcp_copies.refusal(root)


def sha256_file(path) -> str:
    digest = hashlib.sha256()
    with open(path, 'rb') as handle:
        for block in iter(lambda: handle.read(1 << 22), b''):
            digest.update(block)
    return digest.hexdigest()


def write_json(path: Path, data) -> None:
    temporary = path.with_name(path.name + '.tmp')
    temporary.write_text(json.dumps(data, indent=1, ensure_ascii=False) + '\n', encoding='utf-8')
    os.replace(temporary, path)


class Copy:
    """A test copy with a deployed package: its journal, held under the loader's own lock while this runs."""

    def __init__(self, root):
        self.root, self.scratch = Path(os.path.abspath(root)), None
        why = refusal(self.root)
        if why:
            raise OverlayError(why)
        if any(path.startswith(os.path.normcase(str(self.root)) + os.sep) for path in courtesy.games()):
            raise OverlayError('the game of this copy runs: close it first')
        self.journal_path = self.root / 'native-loader' / 'state.json'
        self.lock = self.take_lock()
        try:
            self.journal = json.loads(self.journal_path.read_text(encoding='utf-8'))
        except (OSError, ValueError) as error:
            raise OverlayError(f'no package is deployed here ({error}): run nlctl.exe apply <copy>, or start it once') from None
        if not self.journal.get('current') or self.journal.get('pending'):
            raise OverlayError('no finished deployment here: run nlctl.exe apply <copy>, or start it once')
        self.current = self.journal['current']
        self.files = {f['path'].lower(): f for f in self.current['files']}
        self.kept = self.root / KEPT
        self.edits: list[Path] = []      # placed files that were changed since, where keep_edit() put them
        try:
            self.record = json.loads((self.kept / 'overlay.json').read_text(encoding='utf-8'))
        except (OSError, ValueError):
            self.record = None

    def take_lock(self):
        if os.name != 'nt':
            return None
        kernel32 = ctypes.WinDLL('kernel32', use_last_error=True)
        kernel32.CreateFileW.restype = ctypes.c_void_p
        handle = kernel32.CreateFileW(str(self.root / 'native-loader' / 'lock'), 0xC0000000, 1, None, 4, 0x80, None)
        if handle in (None, ctypes.c_void_p(-1).value):
            raise OverlayError('the loader or nlctl is at work in this copy (native-loader\\lock is held)'
                               if (self.root / 'native-loader').is_dir() else 'the loader has not been set up in this copy')
        return lambda: kernel32.CloseHandle(ctypes.c_void_p(handle))

    def close(self):
        if self.lock:
            self.lock()
            self.lock = None

    # ------------------------------------------------------------ where a file goes

    def deployed(self, text: str) -> str:
        """A path given by hand: relative to the game's folder, and one the loader placed, or a new one beside such."""
        path = text.replace('\\', '/').lstrip('/')
        if ':' in path or any(part in ('', '.', '..') for part in path.split('/')):
            raise OverlayError(f'{text}: give a path relative to the game folder')
        known = self.files.get(path.lower())
        if known:
            return known['path']
        if (self.root / path).exists() and not (self.record and path.lower() in self.record['files']):
            raise OverlayError(f'{path} exists and is not one of the loader\'s files: this tool leaves it alone')
        self.owner(path)
        return path

    def by_name(self, source: Path) -> str:
        found = [f['path'] for f in self.current['files'] if f['path'].lower().endswith('/' + source.name.lower())]
        if len(found) != 1:
            raise OverlayError(f'{source.name} is deployed {len(found)} times: write <file>=<deployed path>' +
                               ''.join('\n  ' + p for p in found[:6]))
        return found[0]

    def owner(self, path: str) -> str:
        """The package a new file belongs to: that of the deployed files nearest to it."""
        folder = os.path.dirname(path).lower()
        while folder:
            for low, entry in self.files.items():
                if low.startswith(folder + '/'):
                    return entry['package']
            folder = os.path.dirname(folder)
        raise OverlayError(f'{path}: the loader has no file near it')

    # ------------------------------------------------------------ putting files there, and back

    def put(self, pairs: list[tuple[Path, str]]) -> list[str]:
        """Places the files. What was there is moved to KEPT first and noted, so --undo works after a power cut too."""
        if self.record and self.record['generation'] != self.current['generation']:
            self.forget()
        record = self.record or {'schema': 1, 'generation': self.current['generation'], 'hold': self.journal.get('hold'),
                                 'files': {}}
        done, todo = [], []
        for source, path in pairs:
            if not source.is_file():
                raise OverlayError(f'{source}: no such file')
            known, digest = self.files.get(path.lower()), sha256_file(source)
            if known and known['sha256'] == digest:
                continue
            todo.append((source, path, digest))
            if path.lower() not in record['files']:
                record['files'][path.lower()] = {'path': path, 'before': known, 'after': digest}
            record['files'][path.lower()]['after'] = digest
        if not todo:
            return []
        self.kept.mkdir(parents=True, exist_ok=True)
        write_json(self.kept / 'overlay.json', record)
        self.record = record
        for source, path, digest in todo:
            target, keep = self.root / path, self.kept / 'files' / path
            target.parent.mkdir(parents=True, exist_ok=True)
            fresh = target.with_name(target.name + '.overlay')
            shutil.copyfile(source, fresh)
            known = self.files.get(path.lower())
            if record['files'][path.lower()]['before'] and not keep.exists() and target.exists():
                keep.parent.mkdir(parents=True, exist_ok=True)
                os.replace(target, keep)
            elif known:
                self.keep_edit(target, path, known['sha256'])
            os.replace(fresh, target)
            info = target.stat()
            entry = {'path': path, 'package': known['package'] if known else self.owner(path), 'sha256': digest,
                     'size': info.st_size, 'mtime': info.st_mtime_ns // 100 + EPOCH, 'adopted': False}
            if known:
                known.update(entry)
            else:
                self.current['files'].append(entry)
                self.files[path.lower()] = entry
            done.append(path)
        self.journal['hold'] = sorted(f"{p['id']}@{p['manifest_sha256']}" for p in self.current['packages'])
        write_json(self.journal_path, self.journal)
        return done

    def undo(self) -> list[str]:
        """Puts back what put() replaced, where the loader has not done so itself with a newer package."""
        if not self.record:
            return []
        if self.record['generation'] != self.current['generation']:
            self.forget()
            return []
        done = []
        for low, entry in self.record['files'].items():
            now, target, keep = self.files.get(low), self.root / entry['path'], self.kept / 'files' / entry['path']
            if entry['before'] is None:
                if now and now['sha256'] == entry['after']:
                    self.current['files'].remove(now)
                    self.keep_edit(target, entry['path'], entry['after'])
                    target.unlink(missing_ok=True)
                    done.append(entry['path'])
            elif keep.exists():
                self.keep_edit(target, entry['path'], entry['after'])
                os.replace(keep, target)
                now.update(entry['before'])
                done.append(entry['path'])
        self.journal['hold'] = self.record['hold']
        write_json(self.journal_path, self.journal)
        self.forget()
        return done

    def keep_edit(self, target: Path, path: str, placed: str):
        """Moves a placed file that somebody has changed since to native-loader/backup/edits instead of losing it
        (AGENTS.md rule 3)."""
        if not target.is_file() or sha256_file(target) == placed:
            return
        place = self.root / 'native-loader' / 'backup' / 'edits' / time.strftime('overlay-%Y%m%d-%H%M%S') / path
        while place.exists():
            place = place.with_name(place.name + '.older')
        place.parent.mkdir(parents=True, exist_ok=True)
        os.replace(target, place)
        self.edits.append(place)

    def forget(self):
        shutil.rmtree(self.kept, ignore_errors=True)
        self.record = None

    # ------------------------------------------------------------ what a branch changed

    def scratch_folder(self, root: Path) -> Path:
        if not self.scratch:
            (root / 'out' / 'tmp').mkdir(parents=True, exist_ok=True)
            self.scratch = Path(tempfile.mkdtemp(prefix='overlay-', dir=root / 'out' / 'tmp'))
        return self.scratch

    def plain(self, source: Path, root: Path) -> Path:
        """A file as the package has it: one that packages/ stores compressed is unpacked first."""
        if source.suffix != '.xz':
            return source
        data = source.read_bytes()
        if data.startswith(b'version https://git-lfs'):
            raise OverlayError(f'{source} is a Git LFS pointer: run git lfs pull')
        target = self.scratch_folder(root) / hashlib.sha256(str(source).encode()).hexdigest()[:12] / source.stem
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(lzma.decompress(data))
        return target

    def branch(self, checkout_root: Path, base: str, say) -> list[tuple[Path, str]]:
        """The deployed place of every shipped file a branch changed: where the same bytes lay before the change, else
        beside the deployed files of its folder."""
        root = Path(os.path.abspath(checkout_root))
        git = remembered.run_git
        since = git(root, 'merge-base', base, 'HEAD').decode().strip()
        names = git(root, 'diff', '--name-only', '--no-renames', '-z', since, '--', *SHIPPED, 'companion/i18n').split(b'\0')
        names += git(root, 'ls-files', '--others', '--exclude-standard', '-z', '--', *SHIPPED).split(b'\0')
        changed = sorted({n.decode('utf-8') for n in names if n})
        by_hash, parts, tops, pairs, lost = {}, {}, {}, [], []
        for entry in self.current['files']:
            kept = (self.record or {'files': {}})['files'].get(entry['path'].lower())
            by_hash.setdefault((kept['before'] if kept and kept['before'] else entry)['sha256'], []).append(entry['path'])

        def old_hashes(name):
            """The SHA-256 a file had in a package built before the branch: by its part's index, or by git (a text file as
            either line ending leaves it)."""
            if name.startswith('packages/'):
                _, part, rest = name.split('/', 2)
                if part not in parts:
                    done = subprocess.run(['git', 'show', f'{since}:packages/{part}/files.json'], cwd=root, capture_output=True)
                    parts[part] = json.loads(done.stdout)['files'] if done.returncode == 0 else {}
                return [parts[part][rest]['sha256']] if rest in parts[part] else []
            done = subprocess.run(['git', 'show', f'{since}:{name}'], cwd=root, capture_output=True)
            text = done.stdout.replace(b'\r\n', b'\n')
            return [hashlib.sha256(d).hexdigest() for d in (done.stdout, text, text.replace(b'\n', b'\r\n'))] if not done.returncode else []

        def before(name, tail):
            return next((p for h in old_hashes(name) for p in by_hash.get(h, ()) if p.lower().endswith('/' + tail.lower())), None)

        def top_of(folder):
            """Where a source folder is deployed, told by any file below it that lies in the same place under it."""
            if folder not in tops:
                tops[folder] = None
                for name in git(root, 'ls-tree', '-r', '--name-only', '-z', since, folder + '/').decode('utf-8').split('\0')[:80]:
                    tail = name[len(folder) + 1:].removesuffix('.xz')
                    place = before(name.removesuffix('.xz'), tail) if tail and not tail.endswith('.md') else None
                    if place:
                        tops[folder] = place[:-len(tail) - 1]
                        break
            return tops[folder]
        for name in changed:
            # A part's source and its patch history build the files in
            # bin/. Inferring a destination from those siblings would put
            # source code under garrysmod/lua and invalidate the test plan.
            if name.startswith('companion/i18n/') or SOURCES.match(name) or name.endswith(('.md', 'files.json')):
                continue
            if not (root / name).is_file():
                lost.append(name + ' (deleted)')
                continue
            path = name.removesuffix('.xz')
            place, folder = before(path, os.path.basename(path)), os.path.dirname(path)
            while not place and folder.count('/') > 0:
                top = top_of(folder)
                place = f'{top}/{path[len(folder) + 1:]}' if top else None
                folder = os.path.dirname(folder)
            pairs.append((self.plain(root / name, root), place)) if place else lost.append(name)
        if any(n.startswith(('companion/i18n/', 'companion/nativeloader/lua/')) for n in changed):
            pairs += self.translations(root)
        if lost:
            say('  not placed (give them as <file or folder>=<deployed path>): ' + ', '.join(lost[:6]) +
                (f' and {len(lost) - 6} more' if len(lost) > 6 else ''))
        return pairs

    def translations(self, root: Path) -> list[tuple[Path, str]]:
        """The interface's translations are built from companion/i18n: built here as the package build does."""
        table = next((f['path'] for f in self.current['files'] if f['path'].endswith('/lua/nativeloader/i18n_data.lua')), None)
        if not table:
            return []
        made = self.scratch_folder(root) / 'i18n'
        made.mkdir()
        done = subprocess.run([sys.executable, '-I', '-B', str(root / 'tools' / 'companion_i18n.py'), 'build', '--out',
                               str(made / 'i18n_data.lua')], cwd=root, capture_output=True, text=True, errors='replace')
        if done.returncode:
            raise OverlayError('companion_i18n.py build: ' + (done.stdout + done.stderr).strip()[-1500:])
        top = os.path.dirname(table)
        return [(p, f'{top}/{p.relative_to(made).as_posix()}') for p in sorted(made.rglob('*.lua'))]

    def folder(self, source: Path, path: str) -> list[tuple[Path, str]]:
        """Every file below a folder, for an add-on the package does not have yet. Pages (*.md) stay out, as in a package."""
        return [(self.plain(p, TOOLS.parent), self.deployed(f'{path}/{p.relative_to(source).as_posix()}'.removesuffix('.xz')))
                for p in sorted(source.rglob('*')) if p.is_file() and p.suffix != '.md']


def find_nlctl(checkouts) -> Path | None:
    for checkout in checkouts:
        for preset in ('win64-release', 'win64-debug'):
            path = Path(checkout) / 'out' / 'build' / preset / 'loader' / 'cli' / 'nlctl.exe'
            if path.is_file():
                return path
    return None


def ask_loader(nlctl: Path, root: Path) -> str | None:
    """What the loader itself would do at the next start (nlctl apply --dry-run): None when it keeps the files."""
    done = subprocess.run([str(nlctl), 'apply', str(root), '--dry-run', '--json'], capture_output=True, text=True,
                          encoding='utf-8', errors='replace')
    try:
        outcome = json.loads(done.stdout).get('outcome')
    except ValueError:
        outcome = (done.stdout + done.stderr).strip()[-400:]
    return None if outcome == 'held' else str(outcome)


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('copy', type=Path, help='the game folder of a test copy')
    parser.add_argument('files', nargs='*', metavar='FILE[=PATH]', help='a file and where the loader put its packaged version')
    parser.add_argument('--branch', action='store_true', help='every shipped file the branch changed, translations included')
    parser.add_argument('--root', type=Path, default=TOOLS.parent, help='with --branch: the checkout (default: this one)')
    parser.add_argument('--base', default='origin/main', help='with --branch: what it is compared with')
    parser.add_argument('--undo', action='store_true', help='put everything back')
    parser.add_argument('--status', action='store_true', help='what is replaced now')
    parser.add_argument('--nlctl', type=Path, help='the nlctl.exe that asks the loader (default: a built one of this clone)')
    args = parser.parse_args(argv)
    if sum((args.undo, args.status, args.branch or bool(args.files))) != 1:
        parser.error('give files or --branch, or --undo, or --status')
    copy = None
    try:
        copy = Copy(args.copy)
        if args.status:
            for entry in (copy.record or {'files': {}})['files'].values():
                print(('new      ' if entry['before'] is None else 'replaced ') + entry['path'])
            print(f"{len((copy.record or {'files': {}})['files'])} files differ from the package")
            return 0
        if args.undo:
            print(f'{len(copy.undo())} files put back')
            for place in copy.edits:
                print(f'changed since it was placed, kept: {place}')
            return 0
        pairs = copy.branch(args.root, args.base, print) if args.branch else []
        for text in args.files:
            source, _, path = text.rpartition('=') if '=' in text else (text, '', '')
            source = Path(os.path.abspath(source))
            if source.is_dir() and path:
                pairs += copy.folder(source, path.replace('\\', '/').strip('/'))
            else:
                pairs.append((source, copy.deployed(path) if path else copy.by_name(source)))
        done = copy.put(pairs)
        for path in done[:12]:
            print(f'  {path}')
        print(f'{len(done)} files placed, {len(pairs) - len(done)} already the same')
        nlctl = args.nlctl or find_nlctl([TOOLS.parent, remembered.main_checkout(TOOLS.parent)])
        copy.close()
        if nlctl and copy.record:
            why = ask_loader(nlctl, copy.root)
            if why:
                copy = Copy(args.copy)
                copy.undo()
                raise OverlayError(f'the next start would deploy again ({why}): the packages it finds are not the deployed ones. '
                                   'Everything is put back. Start the copy once, or run nlctl.exe apply <copy>, then try again')
            print('The next start keeps these files (asked the loader with nlctl apply --dry-run)')
        elif copy.record:
            print('No built nlctl.exe to ask the loader: check native-loader\\logs after the start for "held"')
        return 0
    except (OverlayError, OSError, RuntimeError) as error:
        print(f'overlay: {error}', file=sys.stderr)
        return 1
    finally:
        if copy:
            copy.close()
            if copy.scratch:
                shutil.rmtree(copy.scratch, ignore_errors=True)


if __name__ == '__main__':
    sys.exit(main())
