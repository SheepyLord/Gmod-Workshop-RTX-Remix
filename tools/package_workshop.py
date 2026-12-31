"""Combines native packages into one package, so a single Workshop item can carry everything a
subscriber needs: for example the RTX Remix runtime and the RTX fixes (ADR 0016).

Each --part is a package folder (native/manifest.json beside its files) or a .gma archive, in either
package layout (package_layout.py). The manifests are merged: kinds and the session extras are united,
exactly one part may carry the runtime ("remix") and at most one ReShade ("reshade"), and no file may
come from two parts. Every file is copied and checked against its part's manifest (size, SHA-256). The
result is a package folder (--out) and/or a .gma packed with gmapack (--gma), with addon.json giving the
Workshop title, type and tags, in layout 1 (native/, the default) or, with --layout vanilla, in layout 2,
which vanilla Garry's Mod mounts (ADR 0391). A content digest (the merged manifest without its version
and name, plus the Workshop metadata, and the layout when it is not the default) tells whether two
builds differ. See package_workshop.py.md.
"""
from __future__ import annotations

import argparse
import concurrent.futures
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

sys.path.insert(1, str(Path(__file__).resolve().parent / 'lib'))
import courtesy  # noqa: E402
import pack_textures  # noqa: E402
import recipe_inputs  # noqa: E402
import windows_imports  # noqa: E402

REPO = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(REPO / 'tools' / 'gmapack'))
import gmapack  # noqa: E402
import loader_update_release
import package_layout

MANIFEST = 'native/manifest.json'
# The loader reads at most this much manifest (loader/core/include/nl/package.h, kMaxManifestBytes).
MANIFEST_LIMIT = 1 << 20
KNOWN_KEYS = {'schema', 'id', 'name', 'version', 'kinds', 'requires_loader', 'requires_remix', 'files', 'remix', 'root_files',
              'module_overrides', 'patch_sets', 'session_cvars', 'module_dependencies', 'reshade'}
ADDON_TYPES = ('gamemode', 'map', 'weapon', 'vehicle', 'npc', 'entity', 'tool', 'effects', 'model', 'servercontent')
ADDON_TAGS = ('fun', 'roleplay', 'scenic', 'movie', 'realism', 'cartoon', 'water', 'comic', 'build')
CHUNK = 1 << 20


class CombineError(Exception):
    pass


def check_file_path(rel) -> str:
    """A package path as the loader takes it (manifest.cpp): under native/payload/ or native/root/, forward
    slashes, no empty, . or .. segment, no drive, colon or control character. Checked for every file of
    every part before anything is written: pathlib drops the staging folder before an absolute path, and
    a copy would then open, and empty, that file."""
    if (not isinstance(rel, str) or not rel.startswith(('native/payload/', 'native/root/')) or '\\' in rel or ':' in rel
            or any(ord(c) < 32 or ord(c) == 127 for c in rel) or any(s in ('', '.', '..') for s in rel.split('/'))):
        raise CombineError(f'{rel!r}: not a package path under native/payload/ or native/root/')
    return rel


class Part:
    """One input package: a package folder or a .gma archive (read in place, never extracted whole), in either
    layout (ADR 0391); its files are named and copied by their package paths (native/...) whatever the layout."""

    def __init__(self, path: Path):
        self.path = path
        self.gma = None
        self.entries: dict[str, dict] = {}
        self.folder = None  # layout 2's folder under data_static/native-loader-package/
        try:
            if path.is_dir():
                found = package_layout.folder_layout(path)
                if not found:
                    raise CombineError(f'{path}: no native/manifest.json or {package_layout.PREFIX}<id>/manifest.json')
                self.folder = found[1]
                manifest = path / (package_layout.archive_name(MANIFEST, self.folder) if self.folder else MANIFEST)
                self.manifest = json.loads(manifest.read_text(encoding='utf-8'))
            elif path.is_file():
                self.gma = gmapack.read_gma(str(path))
                by_name = {e['name']: e for e in self.gma.files}
                _, self.folder, presented = package_layout.present(by_name)
                self.entries = {name.replace('\\', '/').lower(): by_name[stored] for name, stored in presented.items()}
                entry = self.entries.get(MANIFEST)
                if not entry:
                    raise CombineError(f'{path}: no native/manifest.json or {package_layout.PREFIX}<id>/manifest.json')
                self.manifest = json.loads(self._read(entry).decode('utf-8'))
            else:
                raise CombineError(f'{path}: not found')
            package_layout.check_folder(self.folder, self.manifest.get('id') if isinstance(self.manifest, dict) else None)
        except SystemExit as error:  # gmapack reports a damaged archive this way
            raise CombineError(f'{path}: {error}') from None
        except package_layout.LayoutError as error:
            raise CombineError(f'{path}: {error}') from None
        except json.JSONDecodeError as error:
            raise CombineError(f'{path}: native/manifest.json is not JSON: {error}') from None
        if not isinstance(self.manifest, dict) or self.manifest.get('schema') != 1:
            raise CombineError(f'{path}: manifest schema must be 1')
        unknown = sorted(set(self.manifest) - KNOWN_KEYS)
        if unknown:
            raise CombineError(f'{path}: manifest keys this tool does not know how to merge: {", ".join(unknown)}')
        files = self.manifest.get('files', {})
        if not isinstance(files, dict):
            raise CombineError(f'{path}: "files" must be an object')
        for rel in files:
            if rel != MANIFEST:
                try:
                    check_file_path(rel)
                except CombineError as error:
                    raise CombineError(f'{path}: {error}') from None

    def _read(self, entry: dict) -> bytes:
        self.gma.fh.seek(entry['offset'])
        return self.gma.fh.read(entry['size'])

    def file(self, rel: str) -> Path:
        """Where a folder part keeps the file of a package path."""
        return self.path / (package_layout.archive_name(rel, self.folder) if self.folder else rel)

    def copy(self, rel: str, target: Path, info: dict, link: bool = False) -> None:
        """Copies one listed file to `target`; its size and SHA-256 must match the part's manifest. `link`: the target is
        packed and deleted, so another name for a folder part's file does (3.8 GB less to write); it is hashed the same."""
        digest, size = hashlib.sha256(), 0
        target.parent.mkdir(parents=True, exist_ok=True)
        source = None if self.gma else self.file(rel)
        if link and source and source.is_file() and not source.is_symlink():
            try:
                os.link(source, target)
            except OSError:
                pass             # another volume: copied below
            else:
                if target.stat().st_size != info.get('size') or sha256_file(target) != info.get('sha256'):
                    raise CombineError(f'{self.path}: {rel} does not match its manifest (size or SHA-256)')
                return
        with open(target, 'wb') as out:
            if self.gma:
                entry = self.entries.get(rel.lower())
                if not entry:
                    raise CombineError(f'{self.path}: {rel} is listed but not in the archive')
                self.gma.fh.seek(entry['offset'])
                remaining = entry['size']
                while remaining:
                    chunk = self.gma.fh.read(min(CHUNK, remaining))
                    if not chunk:
                        raise CombineError(f'{self.path}: {rel} ends early')
                    out.write(chunk)
                    digest.update(chunk)
                    size += len(chunk)
                    remaining -= len(chunk)
            else:
                if not source.is_file() or source.is_symlink():
                    raise CombineError(f'{self.path}: {rel} is listed but not a plain file')
                with open(source, 'rb') as handle:
                    for chunk in iter(lambda: handle.read(CHUNK), b''):
                        out.write(chunk)
                        digest.update(chunk)
                        size += len(chunk)
        if size != info.get('size') or digest.hexdigest() != info.get('sha256'):
            raise CombineError(f'{self.path}: {rel} does not match its manifest (size or SHA-256)')

    def close(self) -> None:
        if self.gma:
            self.gma.close()


def loader_key(requirement: str) -> tuple[int, int, int]:
    match = re.fullmatch(r'>=(\d+)\.(\d+)\.(\d+)', requirement or '')
    if not match:
        raise CombineError(f'requires_loader "{requirement}" is not of the form >=X.Y.Z')
    return tuple(int(n) for n in match.groups())


def merge(manifests: list[dict], ident: str, version: str, name: str | None) -> dict:
    """The combined manifest. Raises CombineError where the parts cannot share one package."""
    out: dict = {'schema': 1, 'id': ident}
    if name:
        out['name'] = name
    out['version'] = version
    kinds: list[str] = []
    for m in manifests:
        for kind in m.get('kinds', []):
            if kind not in kinds:
                kinds.append(kind)
    out['kinds'] = kinds
    loaders = [m['requires_loader'] for m in manifests if 'requires_loader' in m]
    if loaders:
        out['requires_loader'] = max(loaders, key=loader_key)
    if any(m.get('requires_remix') for m in manifests):
        out['requires_remix'] = True
    files: dict[str, dict] = {}
    seen: set[str] = set()
    for m in manifests:
        for rel, info in m.get('files', {}).items():
            if rel == MANIFEST:
                continue
            if rel.lower() in seen:
                raise CombineError(f'{rel} is in more than one part')
            # ADR 0323: native/payload/loader/ holds only a delivered update's four names (activation passes over them).
            if rel.lower().startswith('native/payload/loader/') and not loader_update_release.delivered_name(
                    rel[len('native/payload/loader/'):]):
                raise CombineError(f'{rel}: only a delivered loader update may be under native/payload/loader/')
            seen.add(rel.lower())
            files[rel] = info
    out['files'] = files
    remix = [m['remix'] for m in manifests if 'remix' in m]
    if len(remix) > 1:
        raise CombineError('more than one part carries a runtime ("remix")')
    if remix:
        out['remix'] = remix[0]
    reshade = [m['reshade'] for m in manifests if 'reshade' in m]
    if len(reshade) > 1:
        raise CombineError('more than one part carries ReShade ("reshade")')
    if reshade:
        out['reshade'] = reshade[0]
    for key in ('root_files', 'module_overrides', 'patch_sets', 'module_dependencies'):
        items = [item for m in manifests for item in m.get(key, [])]
        if items:
            out[key] = items
    cvars: dict[str, str] = {}
    for m in manifests:
        for cvar, value in m.get('session_cvars', {}).items():
            clash = next((k for k in cvars if k.lower() == cvar.lower()), None)
            if clash is not None and cvars[clash] != value:
                raise CombineError(f'session variable {cvar} has different values in two parts')
            cvars[clash or cvar] = value
    if cvars:
        out['session_cvars'] = cvars
    return out


def content_digest(manifest: dict, addon: dict, layout: str = package_layout.NATIVE) -> str:
    """SHA-256 of what the package delivers: the manifest without version and name (every file's
    SHA-256 is in it), and the Workshop metadata. Two builds with the same digest are the same item.
    Layout 2 counts too (ADR 0391): switching the item to it is an upload of the same files; layout 1's
    digest is the one it always was."""
    body = {k: v for k, v in manifest.items() if k not in ('version', 'name')}
    record = {'manifest': body, 'addon': addon}
    if layout != package_layout.NATIVE:
        record['layout'] = layout
    text = json.dumps(record, sort_keys=True, separators=(',', ':'))
    return hashlib.sha256(text.encode('utf-8')).hexdigest()


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with open(path, 'rb') as handle:
        for chunk in iter(lambda: handle.read(CHUNK), b''):
            digest.update(chunk)
    return digest.hexdigest()


def find_nlctl() -> Path | None:
    for preset in ('win64-release', 'win64-debug'):
        candidate = REPO / 'out' / 'build' / preset / 'loader' / 'cli' / 'nlctl.exe'
        if candidate.is_file():
            return candidate
    return None


def combine(parts: list[Path], ident: str, version: str, name: str | None, addon: dict, out: Path | None, gma: Path | None,
            force: bool = False, nlctl: Path | None = None, validate: bool = True, layout: str = package_layout.NATIVE,
            texture_cache: Path | None = None) -> dict:
    if len(parts) < 2:
        raise CombineError('give at least two parts')
    if not out and not gma:
        raise CombineError('give --out, --gma or both')
    if layout not in package_layout.LAYOUTS:
        raise CombineError(f'layout {layout!r}: give one of {", ".join(package_layout.LAYOUTS)}')
    for target in (out, gma):
        if target and target.exists() and not force:
            raise CombineError(f'{target} exists; --force replaces it')
    opened = [Part(p) for p in parts]
    try:
        manifest = merge([p.manifest for p in opened], ident, version, name)
        scratch_root = REPO / 'out' / 'tmp'
        scratch_root.mkdir(parents=True, exist_ok=True)
        work = Path(tempfile.mkdtemp(prefix='package-workshop-', dir=scratch_root))
        try:
            folder = work / 'package'
            inside = os.path.normcase(str(folder.resolve())) + os.sep
            # Reserved bytes are authenticated even when generic manifest validation is disabled.
            reserved = {}
            for part in opened:
                for rel, info in part.manifest.get('files', {}).items():
                    name = rel.lower().removeprefix(recipe_inputs.PREFIX)
                    if rel.lower() != recipe_inputs.PREFIX + name or name not in recipe_inputs.LIMITS:
                        continue
                    if rel != recipe_inputs.PREFIX + name or name in reserved:
                        raise CombineError('invalid or duplicate reserved recipe path')
                    if part.gma:
                        member = part.entries.get(rel)
                        if not member or member['size'] > recipe_inputs.LIMITS[name]:
                            raise CombineError('missing or oversized reserved recipe member')
                        data = part._read(member)
                    else:
                        data = recipe_inputs.capture(part.file(rel), name)
                    if len(data) != info['size'] or hashlib.sha256(data).hexdigest() != info['sha256']:
                        raise CombineError('reserved recipe member differs from its manifest')
                    reserved[name] = data
            try:
                recipe_inputs.validate(reserved, nlctl or find_nlctl())
            except recipe_inputs.RecipeError as error:
                raise CombineError(str(error)) from error
            copies = []
            for part in opened:
                for rel, info in part.manifest.get('files', {}).items():
                    if rel != MANIFEST:
                        target = folder / check_file_path(rel)
                        if not os.path.normcase(str(target.resolve())).startswith(inside):
                            raise CombineError(f'{part.path}: {rel} would be written outside the package folder')
                        name = rel.removeprefix(recipe_inputs.PREFIX)
                        if rel == recipe_inputs.PREFIX + name and name in reserved:
                            target.parent.mkdir(parents=True, exist_ok=True)
                            target.write_bytes(reserved[name])
                        elif part.gma:       # one open archive: its files one after another
                            part.copy(rel, target, info)
                        else:
                            copies.append((part, rel, target, info))
            with concurrent.futures.ThreadPoolExecutor(courtesy.jobs()[0]) as pool:
                for done in [pool.submit(part.copy, rel, target, info, out is None) for part, rel, target, info in copies]:
                    done.result()
            # ADR 0750: from here on the package has archives instead of the mods' textures and the sky's.
            packed = None
            if texture_cache:
                try:
                    packed = pack_textures.pack(folder, manifest, cache=texture_cache, log=lambda text: print(text, file=sys.stderr))
                except pack_textures.TexturesError as error:
                    raise CombineError(f'packing the textures: {error}') from None
            # ADR 0423: a native file with a static import of a function only Windows 11 has does not load on Windows 10,
            # nor does anything that links it (RTX IO 0.6.39557084's rtxio.dll took every Windows 10 player's RTX). A
            # delay-load one fails only when it is called, so it is reported.
            found = windows_imports.scan([folder])
            refused = {path: f for path, f in found.items() if any(kind == 'static' for _, _, kind in f)}
            if refused:
                raise CombineError('Windows 10 cannot load ' + '; '.join(windows_imports.describe(refused, folder)) +
                                   ' (functions only Windows 11 has; ADR 0423)')
            import_warnings = ['a Windows 11-only function, delay-loaded: ' + line
                               for line in windows_imports.describe(found, folder)]
            (folder / 'native').mkdir(parents=True, exist_ok=True)
            # Compact (review finding 30): the loader's 1 MiB cap is a hard ceiling, and a union past it fails here
            # rather than in every player's loader.
            text = json.dumps(manifest, separators=(',', ':')) + '\n'
            if len(text.encode('utf-8')) > MANIFEST_LIMIT:
                raise CombineError(f'the combined manifest is {len(text.encode("utf-8"))} bytes; the loader reads at most {MANIFEST_LIMIT}')
            (folder / 'native' / 'manifest.json').write_text(text, encoding='utf-8')
            (folder / 'addon.json').write_text(json.dumps(addon, indent=2) + '\n', encoding='utf-8')
            warnings = list(import_warnings)
            if layout == package_layout.VANILLA:
                # ADR 0391: what vanilla Garry's Mod needs to mount the archive, checked before anything is packed; then
                # the folder takes layout 2's names (renames only).
                entries = [(package_layout.archive_name(rel, ident), info['size']) for rel, info in manifest['files'].items()]
                entries.append((package_layout.archive_name(MANIFEST, ident), (folder / MANIFEST).stat().st_size))
                try:
                    warnings += package_layout.check_vanilla(entries)
                    package_layout.to_vanilla(folder, ident)
                except package_layout.LayoutError as error:
                    raise CombineError(f'layout vanilla: {error}') from None
            # An nlctl built before ADR 0391 reads layout 1 only.
            hint = ' (layout 2 needs an nlctl built with ADR 0391)' if layout == package_layout.VANILLA else ''
            checker = (nlctl or find_nlctl()) if validate else None
            validated = None
            if checker:
                done = subprocess.run([str(checker), 'manifest', str(folder)], capture_output=True, text=True)
                if done.returncode:
                    raise CombineError('nlctl refuses the combined manifest: ' + (done.stdout + done.stderr).strip()[-1500:] + hint)
                validated = str(checker)
            summary = {'id': ident, 'version': version, 'digest': content_digest(manifest, addon, layout),
                       'files': len(manifest['files']), 'bytes': sum(info['size'] for info in manifest['files'].values()),
                       'kinds': manifest['kinds'], 'parts': [str(p) for p in parts], 'validated_by': validated, 'out': None,
                       'gma': None, 'layout': layout}
            if warnings:
                summary['warnings'] = warnings
            if packed:
                summary['packed_textures'] = packed
            if gma:
                gma.parent.mkdir(parents=True, exist_ok=True)
                pack = [sys.executable, '-I', '-B', str(REPO / 'tools' / 'gmapack' / 'gmapack.py'), 'create', '--folder', str(folder),
                        '--out', str(gma), '--quiet']
                if force:
                    pack.append('--force')
                if layout == package_layout.VANILLA:
                    pack.append('--strict')  # gmapack refuses a name off Garry's Mod's whitelist too
                done_pack = subprocess.run(pack, capture_output=True, text=True)
                if done_pack.returncode:
                    raise CombineError('gmapack could not pack the package: ' + (done_pack.stdout + done_pack.stderr).strip()[-1500:])
                summary['gma'] = str(gma)
                summary['gma_bytes'] = gma.stat().st_size
                # The archive itself, as the loader will read it (review finding 30).
                if checker:
                    done = subprocess.run([str(checker), 'manifest', str(gma)], capture_output=True, text=True)
                    if done.returncode:
                        raise CombineError('nlctl refuses the packed archive: ' + (done.stdout + done.stderr).strip()[-1500:] + hint)
                # Counted while the archive was written. Reading 3.8 GB again only gave what Windows still had in memory.
                summary['gma_sha256'] = done_pack.stdout.rsplit('sha256 ', 1)[1].split()[0]
            if out:
                if out.exists():
                    shutil.rmtree(out)
                out.parent.mkdir(parents=True, exist_ok=True)
                shutil.move(str(folder), str(out))
                summary['out'] = str(out)
            return summary
        finally:
            shutil.rmtree(work, ignore_errors=True)
    finally:
        for part in opened:
            part.close()


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--part', action='append', required=True, type=Path,
                        help='a package folder or .gma archive (repeatable; at least two)')
    parser.add_argument('--id', required=True, help='the combined package id')
    parser.add_argument('--version', required=True, help='the combined package version (SemVer)')
    parser.add_argument('--name', help='display name')
    parser.add_argument('--title', required=True, help='the Workshop title (addon.json)')
    parser.add_argument('--description', default='', help='the addon.json description (the Workshop page has its own)')
    parser.add_argument('--type', default='tool', choices=ADDON_TYPES, help='GMod add-on type (default tool)')
    parser.add_argument('--tag', action='append', default=[], choices=ADDON_TAGS, help='GMod add-on tag (repeatable, at most two)')
    parser.add_argument('--out', type=Path, help='package folder to write')
    parser.add_argument('--gma', type=Path, help='.gma archive to write')
    parser.add_argument('--layout', choices=package_layout.LAYOUTS, default=package_layout.NATIVE,
                        help="native: the package under native/, which every released loader reads (default); vanilla: "
                             "under data_static/native-loader-package/<id>/, which vanilla Garry's Mod mounts and loaders "
                             "with ADR 0391 read")
    parser.add_argument('--pack-textures', type=Path, metavar='CACHE', dest='texture_cache',
                        help="pack the textures of the Remix mods and of the sky into archives (ADR 0750); finished ones are kept in this folder")
    parser.add_argument('--nlctl', type=Path, help='nlctl.exe that validates the result (default: the built one, if any)')
    parser.add_argument('--no-validate', action='store_true', help='skip the nlctl check (tests with partial manifests)')
    parser.add_argument('--force', action='store_true', help='replace an earlier folder or archive')
    parser.add_argument('--json', action='store_true', help='print the summary as JSON')
    args = parser.parse_args(argv)
    if len(args.tag) > 2:
        parser.error('at most two tags')
    addon = {'title': args.title, 'type': args.type, 'tags': args.tag, 'description': args.description}
    try:
        summary = combine(args.part, args.id, args.version, args.name, addon, args.out, args.gma, args.force, args.nlctl,
                          not args.no_validate, args.layout, args.texture_cache)
    except (CombineError, recipe_inputs.RecipeError, OSError) as error:
        print(f'package_workshop: {error}', file=sys.stderr)
        return 1
    for warning in summary.get('warnings', []):
        print(f'package_workshop: warning: {warning}', file=sys.stderr)
    if args.json:
        print(json.dumps(summary, indent=2))
    else:
        print(f"{summary['id']} {summary['version']}: {summary['files']} files, {summary['bytes']} bytes, digest {summary['digest'][:16]}")
        if summary['layout'] != package_layout.NATIVE:
            print(f"  layout: {summary['layout']} ({package_layout.PREFIX}{summary['id']}/)")
        for key in ('out', 'gma'):
            if summary[key]:
                print(f'  {key}: {summary[key]}')
    return 0


if __name__ == '__main__':
    sys.exit(main())
