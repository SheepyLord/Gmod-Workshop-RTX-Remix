"""Packs the textures of the RTX package while it is put together (ADR 0750): those of each Remix mod into the archive
textures-1.usdz at the mod's top, and the night sky's into one beside the renderer. tools/texpack does the packing and compares
every texture with what comes back. package_workshop.py calls it; the inputs in packages/ stay as they are.

  python tools/pack_textures.py <package folder> [--texpack FILE] [--cache FOLDER]    # by hand, on a folder of package_workshop --out

See pack_textures.py.md.
"""
from __future__ import annotations

import argparse
import contextlib
import fnmatch
import hashlib
import json
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(1, str(Path(__file__).resolve().parent / 'lib'))
import courtesy  # noqa: E402

REPO = Path(__file__).resolve().parents[1]
ARCHIVE = 'textures-1.usdz'      # a name that the renderer and every loader know (ADR 0340)
MODS = 'native/root/rtx-remix/mods/'
SKY = 'native/payload/runtime/atmosphere/'
# What a program opens as a file, by the mod's folder: it asks Windows for the name, so it finds nothing in an archive.
# tools/tests/test_pack_textures.py looks through the repository for names that are missing here.
LOOSE = {
    'nlglass_rtx': ('textures/crumb.*', 'textures/craze.*'),             # glass/native/grain_view.cpp: the glass crumbs
    'rtx_water': ('textures/*',),                                        # the water's Lua and module name them one by one
}
# The low performance tier's sky (packages/runtime/layers/low.conf) is the large images without their largest level. The renderer
# makes it from those, so the small files stay out of the package once their bytes are proven to be the same.
SMALL = '_4096'
KEPT_DAYS = 14                   # an archive in the cache that no build has used for so long goes


class TexturesError(Exception):
    pass


def find_texpack(log=lambda text: None) -> Path:
    """This checkout's packer, built first when it is missing or older than its source."""
    source = REPO / 'tools' / 'texpack'
    tool = REPO / 'out' / 'build' / 'texpack' / 'texpack.exe'
    if tool.is_file() and tool.stat().st_mtime >= max(path.stat().st_mtime for path in (source / 'texpack.cpp', source / 'CMakeLists.txt')):
        return tool
    log('building texpack.exe')
    done = subprocess.run(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', str(source / 'build.ps1')],
                          cwd=REPO, capture_output=True, text=True, errors='replace')
    if done.returncode or not tool.is_file():
        raise TexturesError('texpack.exe, which packs the textures, cannot be built: ' + (done.stdout + done.stderr).strip()[-1500:])
    return tool


def sha256_file(path: Path) -> str:
    with open(path, 'rb') as handle:
        return hashlib.file_digest(handle, 'sha256').hexdigest()


def is_small_copy(small: bytes, large: bytes) -> bool:
    """Whether `small` is the DDS file `large` without its largest level: the same header but for the halved size and one
    level less, then the same bytes."""
    if small[:4] != b'DDS ' or large[:4] != b'DDS ' or len(small) < 148:
        return False
    header = 148 if large[84:88] == b'DX10' else 128
    word = lambda data, at: int.from_bytes(data[at:at + 4], 'little')  # noqa: E731
    changed = {12: max(1, word(large, 12) // 2), 16: max(1, word(large, 16) // 2), 28: word(large, 28) - 1}
    # The size of the largest level, at 20, follows from the others and is not always written the same way.
    for at in range(0, header, 4):
        if at != 20 and word(small, at) != changed.get(at, word(large, at)):
            return False
    return len(small) > header and large.endswith(small[header:]) and len(large) - len(small) >= len(small) * 2


def groups(files: dict) -> dict[str, list[str]]:
    """{folder of an archive: the textures that go into it}, by package path."""
    found: dict[str, list[str]] = {}
    for rel in files:
        low = rel.lower()
        if not low.endswith('.dds'):
            continue
        if low.startswith(MODS) and low.count('/') > MODS.count('/'):
            mod = low[len(MODS):].split('/', 1)[0]
            inside = low[len(MODS) + len(mod) + 1:]
            if not any(fnmatch.fnmatchcase(inside, pattern) for pattern in LOOSE.get(mod, ())):
                found.setdefault(rel[:len(MODS) + len(mod) + 1], []).append(rel)
        elif low.startswith(SKY) and '/' not in low[len(SKY):]:
            found.setdefault(rel[:len(SKY)], []).append(rel)
    return {folder: sorted(names, key=str.lower) for folder, names in found.items()}


def packed_mods(manifest: dict) -> set[str]:
    """The mods whose files the loader keeps as the package has them. In a create-only one a program or the player writes:
    ~gmod_topbr is the material converter's."""
    prefix = 'rtx-remix/mods/'
    return {item['path'].lower()[len(prefix):] for item in manifest.get('root_files', [])
            if item['policy'] == 'replace-owned' and item['path'].lower().startswith(prefix)}


def pack(folder: Path, manifest: dict, texpack: Path | None = None, cache: Path | None = None, log=lambda text: None) -> dict:
    """Puts the archives into a package folder and its manifest, and takes the packed files out of both."""
    files = manifest['files']
    mods = packed_mods(manifest)
    summary = {'archives': [], 'textures': 0, 'bytes': 0, 'packed_bytes': 0, 'loose': [], 'left_out': []}
    todo = {at: names for at, names in groups(files).items() if at.lower() == SKY or at.lower()[len(MODS):-1] in mods}
    if not todo:
        return summary
    texpack = texpack or find_texpack(log)
    tool = sha256_file(texpack)

    for at, names in sorted(todo.items()):
        if at.lower() == SKY:
            names = drop_small_copies(folder, files, names, summary)
        target = at + ARCHIVE
        if target.lower() in {rel.lower() for rel in files}:
            raise TexturesError(f'{target} is in the package already')
        entries = [(rel[len(at):], rel) for rel in names]
        key = hashlib.sha256(json.dumps([tool, *[(name, files[rel]['sha256']) for name, rel in entries]]).encode()).hexdigest()
        done = from_cache(cache, key, folder / target)
        if done is None:
            started = time.monotonic()
            done = run(texpack, folder, target, entries)
            done['sha256'] = sha256_file(folder / target)
            to_cache(cache, key, folder / target, done)
            log(f'packed {done["textures"]} textures of {at.rstrip("/").rsplit("/", 1)[1]}: {done["bytes"] / 1e6:.1f} to '
                f'{done["archive"] / 1e6:.1f} MB in {time.monotonic() - started:.0f} s')
        loose = {item['name'] for item in done['left_out']}
        for name, rel in entries:
            if name in loose:
                summary['loose'].append(rel)
            else:
                del files[rel]
                (folder / rel).unlink()
        files[target] = {'size': done['archive'], 'sha256': done['sha256']}
        summary['archives'].append(target)
        summary['textures'] += done['textures']
        summary['bytes'] += done['bytes']
        summary['packed_bytes'] += done['archive']
    prune(cache)
    return summary


def drop_small_copies(folder: Path, files: dict, names: list[str], summary: dict) -> list[str]:
    by_name = {rel.lower(): rel for rel in names}
    kept = []
    for rel in names:
        large = by_name.get(rel.lower().replace(SMALL, '', 1)) if SMALL in rel.lower().rsplit('/', 1)[1] else None
        if large and is_small_copy((folder / rel).read_bytes(), (folder / large).read_bytes()):
            del files[rel]
            (folder / rel).unlink()
            summary['left_out'].append(rel)
        else:
            kept.append(rel)
    return kept


def run(texpack: Path, folder: Path, target: str, entries: list[tuple[str, str]]) -> dict:
    listed = folder / (target + '.list')
    listed.write_text(''.join(f'{name}\t{(folder / rel).resolve()}\n' for name, rel in entries), encoding='utf-8', newline='\n')
    try:
        done = subprocess.run([str(texpack), 'pack', str(listed), str(folder / target), '--jobs', str(courtesy.jobs()[0])],
                              capture_output=True, text=True, encoding='utf-8', errors='replace')
    finally:
        listed.unlink()
    if done.returncode:
        raise TexturesError(f'{target}: {(done.stdout + done.stderr).strip()[-1000:]}')
    return json.loads(done.stdout)


# ADR 0723: bytes are worked on once. An archive is named after the packer and the textures' hashes.
def from_cache(cache: Path | None, key: str, target: Path) -> dict | None:
    if cache is None:
        return None
    stored, record = cache / f'{key}.usdz', cache / f'{key}.json'
    try:
        done = json.loads(record.read_text(encoding='utf-8'))
        if stored.stat().st_size != done['archive'] or sha256_file(stored) != done['sha256']:
            return None
        link_or_copy(stored, target)
        os.utime(record)
        return done
    except (OSError, ValueError, KeyError):
        return None


def to_cache(cache: Path | None, key: str, source: Path, done: dict) -> None:
    if cache is None:
        return
    cache.mkdir(parents=True, exist_ok=True)
    stored = cache / f'{key}.usdz'
    stored.unlink(missing_ok=True)
    link_or_copy(source, stored)
    (cache / f'{key}.json').write_text(json.dumps(done), encoding='utf-8')


def link_or_copy(source: Path, target: Path) -> None:
    try:
        os.link(source, target)
    except OSError:
        shutil.copyfile(source, target)


def prune(cache: Path | None) -> None:
    for record in cache.glob('*.json') if cache and cache.is_dir() else ():
        with contextlib.suppress(OSError):
            if time.time() - record.stat().st_mtime > KEPT_DAYS * 86400:
                record.with_suffix('.usdz').unlink(missing_ok=True)
                record.unlink()


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('folder', type=Path, help='a package folder: native/manifest.json with its files')
    parser.add_argument('--texpack', type=Path, help='the packer (default: a built one of this checkout)')
    parser.add_argument('--cache', type=Path, help='a folder that keeps finished archives for the next time')
    args = parser.parse_args(argv)
    path = args.folder / 'native' / 'manifest.json'
    try:
        manifest = json.loads(path.read_text(encoding='utf-8'))
        summary = pack(args.folder, manifest, args.texpack, args.cache, log=print)
    except (OSError, ValueError, KeyError, TexturesError) as error:
        print(f'pack_textures: {error}', file=sys.stderr)
        return 1
    path.write_text(json.dumps(manifest, separators=(',', ':')) + '\n', encoding='utf-8')
    print(f'{summary["textures"]} textures in {len(summary["archives"])} archives, {summary["bytes"] / 1e6:.1f} to '
          f'{summary["packed_bytes"] / 1e6:.1f} MB; {len(summary["left_out"])} small copies left out, {len(summary["loose"])} files kept')
    return 0


if __name__ == '__main__':
    sys.exit(main())
