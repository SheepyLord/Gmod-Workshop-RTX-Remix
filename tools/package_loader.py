"""Builds the end-user bundle of the loader (ADR 0017): a zip to extract into the Garry's Mod folder,
holding the built bin\\win64\\winmm.dll and bin\\win64\\wsock32.dll (ADR 0308), the default
native-loader\\config.json (which allows the project's Workshop item) and a short README, plus a second
zip with their .pdb files. The GitHub workflow runs it after the build; it also runs locally. See
package_loader.py.md.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
import struct
import zipfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
DIST = REPO / 'dist'
NAME = 'gmod-native-loader'


class BundleError(Exception):
    pass


def project_version(repo: Path = REPO) -> str:
    text = (repo / 'CMakeLists.txt').read_text(encoding='utf-8')
    match = re.search(r'project\(\s*\w+\s+VERSION\s+([0-9]+\.[0-9]+\.[0-9]+)', text)
    if not match:
        raise BundleError('CMakeLists.txt names no project VERSION')
    return match.group(1)


def commit_id(repo: Path = REPO) -> str:
    sha = os.environ.get('GITHUB_SHA', '')
    if not sha:
        done = subprocess.run(['git', 'rev-parse', 'HEAD'], cwd=repo, capture_output=True, text=True)
        sha = done.stdout.strip()
    if not re.fullmatch(r'[0-9a-f]{40}', sha):
        raise BundleError('cannot tell the commit (no GITHUB_SHA, and git rev-parse HEAD failed)')
    return sha[:8]


def sha256(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()


def check_config(text: str) -> None:
    """The shipped config.json must be what the loader accepts: strict JSON, schema 1, an allowlist."""
    try:
        config = json.loads(text)
    except ValueError as error:
        raise BundleError(f'dist/native-loader/config.json is not JSON: {error}') from None
    if not isinstance(config, dict) or config.get('schema') != 1 or not isinstance(config.get('allow'), dict):
        raise BundleError('dist/native-loader/config.json must be schema 1 with an "allow" object')
    extra = set(config) - {'schema', 'enabled', 'allow', 'remix', 'patch_sets'}
    if extra:
        raise BundleError(f'dist/native-loader/config.json has keys the loader refuses: {", ".join(sorted(extra))}')


def write_zip(path: Path, members: dict[str, bytes]) -> None:
    """A zip whose members keep a fixed time, so two builds of the same files give the same bytes."""
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_suffix('.zip.part')
    with zipfile.ZipFile(temporary, 'w', compression=zipfile.ZIP_DEFLATED, compresslevel=9) as bundle:
        for name in sorted(members):
            info = zipfile.ZipInfo(name, date_time=(2026, 1, 1, 0, 0, 0))
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = 0o644 << 16
            bundle.writestr(info, members[name])
    os.replace(temporary, path)


# The loader's files, both in bin\win64 (ADR 0308). winmm.dll is the loader: it starts at the executable's entry point on
# Garry's Mod's x86-64 branch, and takes the launcher route that wsock32.dll hands it on the main, prerelease and dev
# branches. wsock32.dll (from loader 1.0.5, ADR 0324) is a forwarder that holds none of the loader, its signing table
# included: only winmm.dll carries one, and both carry the same build's resource mark.
BOOTSTRAPS = ('winmm', 'wsock32')
LOADER, FORWARDER = 'winmm', 'wsock32'


def approved_table(tier, table=None):
    table = table or (REPO / 'loader/core/src/project_keys.inc').read_text(encoding='ascii')
    rows = []
    for line in table.splitlines():
        line = line.strip()
        if not line or line.startswith('//'):
            continue
        match = re.fullmatch(r'NL_KEY\("([a-zA-Z0-9][a-zA-Z0-9_.-]{0,63})",\s*(both|render_recipes|loader_update),\s*"([A-Za-z0-9+/]{86}==)",\s*(development|release)\)', line)
        if not match:
            raise BundleError('unrecognized project key table row')
        ident, purpose, point, kind = match.groups()
        if kind == 'release' or tier == 'development':
            rows.append(f"{ident}|{dict(both=3, render_recipes=1, loader_update=2)[purpose]}|{kind[0].upper()}|{point}\n")
    if tier == 'release' and not rows:
        raise BundleError('release public key missing')
    return ('NL-PROJECT-KEYS/1\n' + tier + '\n' + ''.join(rows) + 'END\n').encode('ascii')


def trust_sections(image):
    """The .nltrust sections of a PE32+ image (raises ValueError or struct.error when its headers do not hold)."""
    pe, = struct.unpack_from('<I', image, 60)
    count, = struct.unpack_from('<H', image, pe + 6)
    opt, = struct.unpack_from('<H', image, pe + 20)
    if image[pe:pe + 4] != b'PE\0\0' or struct.unpack_from('<H', image, pe + 24)[0] != 0x20b:
        raise ValueError
    marks = []
    for i in range(count):
        at = pe + 24 + opt + i * 40
        if image[at:at + 8] != b'.nltrust':
            continue
        size, _, stored, ptr = struct.unpack_from('<IIII', image, at + 8)
        if size > stored or ptr + stored > len(image):
            raise ValueError
        marks.append(image[ptr:ptr + size])
    return marks


def linked_table(image):
    """Read precisely one table section in a PE32+ image. Resources alone cannot establish trust."""
    try:
        mark, = trust_sections(image)
        header, tier, _ = mark.split(b'\n', 2)
        if header != b'NL-PROJECT-KEYS/1' or tier not in (b'release', b'development'):
            raise ValueError
        tier = tier.decode('ascii')
        if mark != approved_table(tier):
            raise ValueError
        return tier, sha256(mark)
    except (ValueError, struct.error):
        raise BundleError('missing, test-only or unknown linked signing table identity') from None


def nlctl_candidates(build_dir):
    """The nlctl.exe files that may vouch for a build's table: the one built beside it first, then this checkout's."""
    return [build_dir.parent / 'cli/nlctl.exe',
            *(REPO / 'out/build' / preset / 'loader/cli/nlctl.exe' for preset in ('win64-release', 'win64-debug'))]


# tools\build.ps1 -ReleaseTrust writes this file into the build folder it configures (out\build\<preset>), and every
# other build.ps1 run removes it: a local rehearsal of the tag's release-trust gate, which the command line never
# bundles (package_loader.py.md).
REHEARSAL_MARK = 'release-trust-rehearsal.txt'


def rehearsal(build_dir):
    return any((folder / REHEARSAL_MARK).is_file() for folder in (build_dir, *list(build_dir.parents)[:3]))


def validate_points(build_dir, identity):
    # The verifier that accompanies the build must import every enrolled point before bundling. Only an nlctl whose
    # own linked table is this identity (the same tier and rows) can vouch for it.
    for exe in nlctl_candidates(build_dir):
        if exe.is_file() and linked_table(exe.read_bytes()) == identity:
            if subprocess.run([str(exe), 'check-keys'], capture_output=True, timeout=20).returncode:
                raise BundleError('an enrolled project public point is unusable')
            return
    raise BundleError('no matching nlctl for signing table validation')


def bundle(build_dir: Path, out: Path, version: str, commit: str, dist: Path = DIST, require_release: bool = False,
           refuse_rehearsal: bool = False) -> dict:
    images = {}
    for name in BOOTSTRAPS:
        dll = build_dir / f'{name}.dll'
        if not dll.is_file():
            raise BundleError(f'{dll} does not exist: build first (tools\\build.ps1 -Config Release)')
        images[name] = dll.read_bytes()
        if images[name][:2] != b'MZ':
            raise BundleError(f'{dll} is not a Windows image')
        if 'NATIVE_LOADER_TEST_HOOKS'.encode('utf-16-le') in images[name]:
            raise BundleError(f'{name}.dll is a test build (NL_TEST_HOOKS); it cannot be bundled')
    # The signing table is the loader's, winmm.dll's; the forwarder must hold none (ADR 0324), and both files must be the
    # same kind of build: a tag's release build marks both in their version resources.
    tier, identity = linked_table(images[LOADER])
    release_mark = 'NATIVE_LOADER_RELEASE_BUILD'.encode('utf-16-le')
    if (release_mark in images[LOADER]) != (tier == 'release'):
        raise BundleError('version resource and linked signing table disagree')
    try:
        forwarder_tables = trust_sections(images[FORWARDER])
    except (ValueError, struct.error):
        raise BundleError(f'{FORWARDER}.dll is not a 64-bit Windows image') from None
    if forwarder_tables:
        raise BundleError(f'{FORWARDER}.dll carries a signing table: it must be the forwarder, which holds none of the loader')
    if (release_mark in images[FORWARDER]) != (tier == 'release'):
        raise BundleError(f'{FORWARDER}.dll and {LOADER}.dll are not the same kind of build (release or not)')
    if require_release and tier != 'release':
        raise BundleError('a tagged bundle requires release signing identity')
    if refuse_rehearsal and tier == 'release' and rehearsal(build_dir):
        raise BundleError('this build is a local release-trust rehearsal (tools\\build.ps1 -ReleaseTrust) and is never '
                          'bundled: build again without -ReleaseTrust, or let the tag\'s workflow make the release')
    if approved_table(tier).count(b'|'):
        validate_points(build_dir, (tier, identity))
    config = (dist / 'native-loader' / 'config.json').read_text(encoding='utf-8')
    check_config(config)
    readme = (dist / 'README-native-loader.txt').read_text(encoding='utf-8')
    stem = f'{NAME}-{version}+{commit}'
    main_zip = out / f'{stem}.zip'
    members = {f'bin/win64/{name}.dll': image for name, image in images.items()}
    members['native-loader/config.json'] = config.replace('\r\n', '\n').replace('\n', '\r\n').encode('utf-8')
    members['README-native-loader.txt'] = readme.replace('\r\n', '\n').replace('\n', '\r\n').encode('utf-8')
    write_zip(main_zip, members)
    summary = {'version': version, 'commit': commit, 'build': tier, 'key_table_sha256': identity}
    for name, image in images.items():
        summary[f'{name}_sha256'] = sha256(image)
        summary[f'{name}_bytes'] = len(image)
    summary.update({'bundle': str(main_zip), 'bundle_sha256': sha256(main_zip.read_bytes()), 'symbols': None})
    # The symbols zip holds a .pdb for every file whose build wrote one; a build without any has none.
    symbols = {f'{name}.pdb': (build_dir / f'{name}.pdb').read_bytes() for name in BOOTSTRAPS if (build_dir / f'{name}.pdb').is_file()}
    if symbols:
        symbols_zip = out / f'{stem}-symbols.zip'
        write_zip(symbols_zip, symbols)
        summary['symbols'] = str(symbols_zip)
    return summary


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--config', default='Release', choices=['Debug', 'Release'], help='which build to bundle (default Release)')
    parser.add_argument('--build-dir', type=Path,
                        help='folder holding winmm.dll, wsock32.dll and their .pdb files (default: the --config build)')
    parser.add_argument('--out', type=Path, default=REPO / 'out' / 'dist', help='where the zips go (default out\\dist)')
    parser.add_argument('--require-release', action='store_true', help='refuse a development signing identity')
    parser.add_argument('--json', action='store_true', help='print the summary as JSON')
    args = parser.parse_args(argv)
    build_dir = args.build_dir or REPO / 'out' / 'build' / f'win64-{args.config.lower()}' / 'loader' / 'proxy'
    try:
        summary = bundle(build_dir, args.out, project_version(), commit_id(), require_release=args.require_release,
                         refuse_rehearsal=True)
    except (BundleError, OSError) as error:
        print(f'package_loader: {error}', file=sys.stderr)
        return 1
    if args.json:
        print(json.dumps(summary, indent=2))
    else:
        print(f"{summary['bundle']} (" + ', '.join(f"{name}.dll {summary[name + '_sha256'][:16]}" for name in BOOTSTRAPS) + ')')
        if summary['symbols']:
            print(summary['symbols'])
    return 0


if __name__ == '__main__':
    sys.exit(main())
