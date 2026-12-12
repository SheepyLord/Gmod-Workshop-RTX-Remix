"""The two layouts of a native-loader package (ADR 0391, docs/PACKAGE_FORMAT.md), for the tools that write and read
package archives as the loader does (nl::package in loader/core/src/package.cpp):

  native   layout 1, which every released loader reads: native/manifest.json, native/payload/..., native/root/...;
           vanilla Garry's Mod refuses the whole archive ("File not on whitelist: native/manifest.json").
  vanilla  layout 2, which vanilla Garry's Mod mounts and loaders from ADR 0391 read: the package is a folder of its
           own, data_static/native-loader-package/<id>/, with the manifest byte for byte as <id>/manifest.json and
           every other file native/<x> as <id>/<x>.dat; anything else in the archive is Garry's Mod's own content.

The manifest is the same in both, so a package version (its id and the manifest's SHA-256) is the same in both.
See package_layout.py.md.
"""
from __future__ import annotations

import os
import sys
from pathlib import Path

sys.path.insert(0, os.path.join(os.path.dirname(os.path.abspath(__file__)), 'gmapack'))
import gmapack  # noqa: E402

NATIVE = 'native'
VANILLA = 'vanilla'
LAYOUTS = (NATIVE, VANILLA)
MANIFEST = 'native/manifest.json'
PREFIX = 'data_static/native-loader-package/'  # nl::manifest::kDataStaticPrefix
SUFFIX = '.dat'                                # nl::manifest::kDataStaticSuffix
# Vanilla Garry's Mod refuses an archive that holds a file over 2,000,000,000 bytes, or whose data runs past
# 0xFFFFFFFF bytes ("file size too large (above 4GB)"): filesystem_stdio.dll, docs/RESEARCH.md. The loader reads
# such an archive all the same.
MAX_FILE_BYTES = 2_000_000_000
MAX_DATA_BYTES = 0xFFFFFFFF
_ASCII_LOWER = str.maketrans('ABCDEFGHIJKLMNOPQRSTUVWXYZ', 'abcdefghijklmnopqrstuvwxyz')


class LayoutError(Exception):
    pass


def fold(name: str) -> str:
    """ASCII letters lowercased, nothing else: how the loader compares names (nl::paths::fold)."""
    return name.translate(_ASCII_LOWER)


def archive_name(path: str, ident: str) -> str:
    """Layout 2's name of a package path: native/manifest.json is <prefix><id>/manifest.json, native/<x> is
    <prefix><id>/<x>.dat."""
    if fold(path) == MANIFEST:
        return f'{PREFIX}{ident}/manifest.json'
    if not fold(path).startswith('native/') or len(path) == len('native/'):
        raise LayoutError(f'{path}: not a package path under native/')
    return f'{PREFIX}{ident}/{path[len("native/"):]}{SUFFIX}'


def is_manifest(name: str) -> bool:
    """Whether a stored name is a package's manifest in either layout (nl::manifest::manifest_name)."""
    folded = fold(name)
    if folded == MANIFEST:
        return True
    if not folded.startswith(PREFIX):
        return False
    _, slash, rest = folded[len(PREFIX):].partition('/')
    return bool(slash) and rest == 'manifest.json'


def present(names) -> tuple[str, str | None, dict[str, str]]:
    """The package in a container's stored names, as the loader reads it: (layout, layout 2's folder or None,
    {presented name: stored name}). Layout 1, and a container without a package, present every name as stored;
    layout 2 presents only its package's folder, under layout 1's names. Raises LayoutError where the loader refuses
    the container: both layouts, two manifests, a file under the prefix outside its folder or without .dat. That the
    folder is the manifest's id is check_folder()'s, once the manifest is read."""
    names = list(names)
    native_manifest, native_files, prefixed, manifests = False, [], [], []
    for name in names:
        folded = fold(name)
        if folded.startswith('native/'):
            native_files.append(name)
            native_manifest = native_manifest or folded == MANIFEST
        elif folded.startswith(PREFIX):
            prefixed.append(name)
            if is_manifest(name):
                manifests.append(name)
    if not manifests:
        if native_manifest and prefixed:
            raise LayoutError(f'it holds both package layouts, {MANIFEST} and {prefixed[0]}; a package archive uses one of them')
        return NATIVE, None, {name: name for name in names}
    if native_files:
        raise LayoutError(f'it holds both package layouts, {native_files[0]} and {manifests[0]}; '
                          'a package archive uses one of them')
    if len(manifests) > 1:
        raise LayoutError(f'{len(manifests)} package manifests under {PREFIX} ({manifests[0]} and {manifests[1]}); '
                          'a package archive holds one package')
    start = len(PREFIX)
    folder = manifests[0][start:manifests[0].index('/', start)]
    key = fold(folder) + '/'
    out, seen = {}, set()
    for name in prefixed:
        rest = fold(name)[start:]
        if not rest.startswith(key):
            raise LayoutError(f"{name} is under {PREFIX} but outside the package's folder {folder}/")
        inner = rest[len(key):]
        if inner == 'manifest.json':
            presented = MANIFEST
        elif len(inner) > len(SUFFIX) and inner.endswith(SUFFIX) and inner[-len(SUFFIX) - 1] != '/':
            presented = 'native/' + name[start + len(key):len(name) - len(SUFFIX)]
        else:
            raise LayoutError(f"{name} is not <name>{SUFFIX}: in a package's folder under {PREFIX} every file but "
                              f'manifest.json ends in {SUFFIX}')
        if fold(presented) in seen:
            raise LayoutError(f"{name} stands for {presented}, which another file of the package's folder already stands for")
        seen.add(fold(presented))
        out[presented] = name
    return VANILLA, folder, out


def check_folder(folder: str | None, ident) -> None:
    """Layout 2's folder is the manifest's id (case aside), as the loader requires."""
    if folder is not None and (not isinstance(ident, str) or fold(folder) != fold(ident)):
        raise LayoutError(f"its folder {PREFIX}{folder}/ is not named after its manifest's id {ident!r}")


def check_vanilla(entries) -> list[str]:
    """What vanilla Garry's Mod needs to mount a layout-2 archive, for its (name, size) entries: every name on its
    whitelist (gmapack.WHITELIST, the table gmad and the game check) and no file over MAX_FILE_BYTES; raises
    LayoutError otherwise. Returns the warnings: data past MAX_DATA_BYTES, which vanilla Garry's Mod refuses to mount
    and the loader still reads."""
    entries = list(entries)
    refused = [name for name, _ in entries if not gmapack.whitelisted(name)]
    if refused:
        raise LayoutError(f"{len(refused)} name(s) Garry's Mod's whitelist refuses, so vanilla Garry's Mod would not "
                          f"mount the archive: {', '.join(refused[:5])}")
    large = [(name, size) for name, size in entries if size > MAX_FILE_BYTES]
    if large:
        raise LayoutError(f"{large[0][0]} is {large[0][1]:,} bytes; vanilla Garry's Mod refuses an archive holding a file "
                          f'over {MAX_FILE_BYTES:,} bytes')
    total = sum(size for _, size in entries)
    if total > MAX_DATA_BYTES:
        return [f"the archive holds {total:,} bytes of data, past 4 GiB: vanilla Garry's Mod refuses to mount it "
                '(the loader still reads it); split the package to keep it mountable']
    return []


def to_vanilla(folder: Path, ident: str) -> list[str]:
    """Turns a layout-1 package folder into layout 2 in place: native/manifest.json and every file below native/ are
    renamed to their layout-2 names (renames, nothing is copied) and native/ goes; addon.json and anything else stay.
    Returns the new names, relative to the folder. Refuses a name that is taken."""
    folder = Path(folder)
    native = folder / 'native'
    moved = []
    for path in sorted(p for p in native.rglob('*') if p.is_file()):
        name = archive_name('native/' + path.relative_to(native).as_posix(), ident)
        target = folder / name
        if os.path.lexists(target):
            raise LayoutError(f'{name} is in the way of the package file it would hold')
        target.parent.mkdir(parents=True, exist_ok=True)
        os.rename(path, target)
        moved.append(name)
    for directory in sorted((p for p in native.rglob('*') if p.is_dir()), key=lambda p: len(p.parts), reverse=True):
        directory.rmdir()
    native.rmdir()
    return moved


def folder_layout(folder: Path) -> tuple[str, str | None] | None:
    """A package folder's layout and layout 2's folder name, from its manifests alone: native/manifest.json, or one
    data_static/native-loader-package/<id>/manifest.json. None if it holds neither; LayoutError for both, or for two
    manifests under the prefix, which the loader refuses (it also checks the folder's other files)."""
    folder = Path(folder)
    native = (folder / MANIFEST).is_file()
    found = sorted(p for p in (folder / PREFIX).glob('*/manifest.json') if p.is_file()) if (folder / PREFIX).is_dir() else []
    if native and found:
        raise LayoutError(f'{folder} holds both package layouts, {MANIFEST} and {PREFIX}{found[0].parent.name}/manifest.json')
    if len(found) > 1:
        raise LayoutError(f'{folder} holds {len(found)} package manifests under {PREFIX}; a package folder holds one package')
    if native:
        return NATIVE, None
    return (VANILLA, found[0].parent.name) if found else None
