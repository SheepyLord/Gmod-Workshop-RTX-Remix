"""Make and sign the loader-update record (and, for a release, its two DLL assets) through its whole life cycle."""
import argparse
from datetime import datetime, timedelta, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import zipfile

PROJECT = 'https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases'
DIGEST = re.compile(r'[0-9a-f]{64}')
NUMBER = r'(?:0|[1-9][0-9]*)'
VERSION = re.compile(rf'({NUMBER})\.({NUMBER})\.({NUMBER})(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?')
CAP = 16 << 20
# A record is valid for 180 days. Renewal is a manual step (mode renew), so the period is long enough that a
# missed reminder does not stop updates for months, and short enough that a record signed with a key that was
# lost or retired stops being accepted within half a year. Clients read an expired record as "no update
# information", never as an error. Renew with every release and whenever fewer than 30 days remain.
VALIDITY = timedelta(days=180)
MODES = ('make', 'renew', 'disable', 'revoke', 'import')


def precedence(value):
    match = VERSION.fullmatch(value) if isinstance(value, str) and len(value) <= 128 else None
    if not match:
        raise ValueError('Expected a SemVer version without build metadata.')
    core = tuple(map(int, match.groups()[:3]))
    if max(core) >= 2**64:
        raise ValueError('Version component too large.')
    parts = match[4].split('.') if match[4] else []
    if any(p.isdecimal() and p != str(int(p)) for p in parts):
        raise ValueError('Leading zero in a prerelease identifier.')
    return core, not parts, tuple((0, int(p)) if p.isdecimal() else (1, p) for p in parts)


def prerelease(version):
    return '-' in version


def unique_object(pairs):
    result = dict(pairs)
    if len(result) != len(pairs):
        raise ValueError('Duplicate key in the previous record.')
    return result


def asset(name, data):
    return {'asset': name, 'size': len(data), 'sha256': hashlib.sha256(data).hexdigest()}


def stamp(dt):
    return dt.strftime('%Y-%m-%dT%H:%M:%SZ')


def previous_record(folder, nlctl):
    """The record now published, believed only after nlctl verifies its signature for loader-update."""
    file = Path(folder) / 'loader-update.json'
    if not file.is_file() or not file.with_name(file.name + '.sig').is_file():
        raise ValueError('The previous record and its signature are required: ' + str(file))
    subprocess.run([nlctl, 'verify', '--purpose', 'loader-update', file], check=True, capture_output=True)
    record = json.loads(file.read_bytes().decode('utf-8'), object_pairs_hook=unique_object)
    if record.get('schema') != 1 or not isinstance(record.get('sequence'), int):
        raise ValueError('The previous record is not a schema-1 loader-update record.')
    return record


def check_digests(values):
    if any(not isinstance(h, str) or not DIGEST.fullmatch(h) for h in values) or len(set(values)) != len(values):
        raise ValueError('Expected unique lowercase SHA-256 digests.')
    return list(values)


def sequence_now(now, previous):
    # The signing time in whole seconds: it grows without a counter anyone keeps. Two records signed in one second,
    # or a clock behind the last record, still get a greater number.
    return max(int(now.timestamp()), (previous['sequence'] + 1) if previous else 1)


def release_files(bundle, version, require_release):
    stem = 'gmod-native-loader-' + version
    if not re.fullmatch(re.escape(stem) + r'\+[0-9a-f]{7,40}\.zip', bundle.name):
        raise ValueError('The manual bundle does not match the release tag.')
    if not 0 < bundle.stat().st_size <= 256 << 20:
        raise ValueError('The manual bundle exceeds its size limit.')
    files, images = {}, {}
    with zipfile.ZipFile(bundle) as archive:
        if len(archive.namelist()) != len(set(archive.namelist())):
            raise ValueError('A bundle member is duplicated.')
        for name in ('winmm', 'wsock32'):
            path = 'bin/win64/' + name + '.dll'
            info = archive.getinfo(path)
            if not 0 < info.file_size <= CAP:
                raise ValueError('DLL exceeds its size limit.')
            image = archive.read(info)
            if not image.startswith(b'MZ') or 'NATIVE_LOADER_TEST_HOOKS'.encode('utf-16-le') in image:
                raise ValueError('The bundle contains an invalid or test-only bootstrap.')
            if require_release and 'NATIVE_LOADER_RELEASE_BUILD'.encode('utf-16-le') not in image:
                raise ValueError('Tagged releases require release-trust DLLs.')
            asset_name = stem + '-' + name + '.dll'
            images[asset_name] = image
            files[path] = asset(asset_name, image)
    if len({f['sha256'] for f in files.values()}) != 2:
        raise ValueError('The bundle has two identical bootstrap images.')
    release = dict(version=version, url=PROJECT + '/tag/v' + version,
                   zip=asset(bundle.name, bundle.read_bytes()), files=files)
    return release, images


def make(previous, bundle, version, now, require_release=False, allow_prerelease=False):
    """A new release's record: the previous record's history plus the previous release's own pair."""
    precedence(version)
    if prerelease(version) and not allow_prerelease:
        raise ValueError('A prerelease would be offered to every player; pass --allow-prerelease to mean it.')
    known, revoked = [], []
    if previous:
        before = previous['release']['version']
        if precedence(version) <= precedence(before):
            raise ValueError('The release is not newer than the one the previous record offers.')
        known = list(previous['known'])
        pair = previous['release']['files']
        known.append(dict(version=before, winmm=pair['bin/win64/winmm.dll']['sha256'],
                          wsock32=pair['bin/win64/wsock32.dll']['sha256']))
        revoked = check_digests(previous['revoked'])
    seen = set()
    for row in known:
        if set(row) != {'version', 'winmm', 'wsock32'} or row['version'] in seen:
            raise ValueError('The previous record has an invalid known release.')
        check_digests([row['winmm'], row['wsock32']])
        seen.add(row['version'])
    release, images = release_files(bundle, version, require_release)
    record = dict(schema=1, sequence=sequence_now(now, previous), issued=stamp(now), expires=stamp(now + VALIDITY),
                  disabled=False, release=release, revoked=revoked, known=known)
    return record, images


def change(previous, mode, now, digests=()):
    """Renew, disable or revoke for the release the previous record names: same release, newer sequence."""
    if not previous:
        raise ValueError(mode + ' needs the published record (--previous).')
    record = dict(previous, sequence=sequence_now(now, previous), issued=stamp(now), expires=stamp(now + VALIDITY))
    if mode == 'disable':
        record['disabled'] = True
    if mode == 'revoke':
        if not digests:
            raise ValueError('revoke needs at least one --digest.')
        record['revoked'] = check_digests(list(dict.fromkeys(list(previous['revoked']) + list(digests))))
    return record


def emit(record, images, out):
    raw = (json.dumps(record, indent=2) + '\n').encode('utf-8')
    if len(raw) > 65536:
        raise ValueError('The update record exceeds 64 KiB.')
    out.mkdir(parents=True, exist_ok=True)
    for name, data in images.items():
        (out / name).write_bytes(data)
    file = out / 'loader-update.json'
    file.write_bytes(raw)
    return file


# ADR 0321: the RTX package carries the latest release's record, signature and two DLLs as payload, in the fixes
# part under loader/ (native/payload/loader/ in the package). Only a released loader is ever imported there.
RECORD = 'loader-update.json'
PART, FOLDER = 'fixes', 'loader'
RECORD_CAP, SIDECAR_CAP = 64 * 1024, 8192


def delivered_files(folder, require_release=True):
    """The release's four files in `folder`, checked against the record: {name: bytes}. Nothing else may be there.

    The signature is not checked here (the package build does not hold the release key's trust); `import` checks it
    with the release build's nlctl before anything is stored."""
    folder = Path(folder)
    names = sorted(item.name for item in folder.iterdir())
    raw = (folder / RECORD).read_bytes()
    if len(raw) > RECORD_CAP or not (folder / (RECORD + '.sig')).is_file() or \
            (folder / (RECORD + '.sig')).stat().st_size > SIDECAR_CAP:
        raise ValueError('The release record or its signature is missing or too large.')
    record = json.loads(raw.decode('utf-8'), object_pairs_hook=unique_object)
    if record.get('schema') != 1 or set(record) != {'schema', 'sequence', 'issued', 'expires', 'disabled', 'release',
                                                    'revoked', 'known'}:
        raise ValueError('Not a schema-1 loader-update record.')
    version = record['release']['version']
    precedence(version)
    if prerelease(version):
        raise ValueError('Only a released loader is carried by the package, not the prerelease ' + version + '.')
    files = {RECORD: raw, RECORD + '.sig': (folder / (RECORD + '.sig')).read_bytes()}
    for name in ('winmm', 'wsock32'):
        entry = record['release']['files']['bin/win64/' + name + '.dll']
        asset = entry['asset']
        if asset != 'gmod-native-loader-%s-%s.dll' % (version, name):
            raise ValueError('An asset name is not the release pattern: ' + asset)
        data = (folder / asset).read_bytes()
        if len(data) != entry['size'] or hashlib.sha256(data).hexdigest() != entry['sha256']:
            raise ValueError(asset + ' is not the file the signed record names.')
        if require_release and 'NATIVE_LOADER_RELEASE_BUILD'.encode('utf-16-le') not in data:
            raise ValueError(asset + ' is not a release build.')
        files[asset] = data
    if names != sorted(files):
        raise ValueError('The release folder must hold exactly the record, its signature and the two DLLs: ' +
                         ', '.join(sorted(set(names) - set(files))))
    return files


def import_release(folder, nlctl, packages=None, require_release=True):
    """Check a published release's files and store them as the package's delivered update, replacing the last."""
    import inputs
    subprocess.run([str(nlctl), 'verify', '--purpose', 'loader-update', str(Path(folder) / RECORD)], check=True,
                   capture_output=True)
    files = delivered_files(folder, require_release)
    scratch = Path(__file__).resolve().parents[1] / 'out/tmp'
    scratch.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=scratch) as tmp:
        stage = Path(tmp) / FOLDER
        stage.mkdir()
        for name, data in files.items():  # exactly the bytes checked above
            (stage / name).write_bytes(data)
        kwargs = {'packages': packages} if packages else {}
        return inputs.import_files(PART, [(stage, FOLDER)], [], None, True, log=lambda *_: None, **kwargs)


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('mode', choices=MODES)
    p.add_argument('--out', type=Path)
    p.add_argument('--release', type=Path, help='import: a folder holding a published release\'s record, signature and DLLs')
    p.add_argument('--nlctl', type=Path, required=True)
    p.add_argument('--key-env', default='NL_LOADER_UPDATE_KEY')
    p.add_argument('--previous', type=Path, help='folder with the published loader-update.json and its .sig')
    p.add_argument('--first', action='store_true', help='make: no earlier release can update itself')
    p.add_argument('--bundle', type=Path)
    p.add_argument('--tag')
    p.add_argument('--require-release', action='store_true')
    p.add_argument('--allow-prerelease', action='store_true')
    p.add_argument('--digest', action='append', default=[], help='revoke: a DLL SHA-256, repeatable')
    p.add_argument('--now', help=argparse.SUPPRESS)  # tests only: a fixed signing time
    args = p.parse_args(argv)
    try:
        if args.mode == 'import':
            if not args.release:
                raise ValueError('import needs --release <folder>.')
            summary = import_release(args.release, args.nlctl)
            print(json.dumps(summary, indent=1))
            return 0
        if not args.out:
            raise ValueError('--out is required.')
        if not os.environ.get(args.key_env):
            raise ValueError('The loader-update signing secret is missing. Nothing was signed.')
        now = datetime.fromisoformat(args.now) if args.now else datetime.now(timezone.utc)
        if args.previous and args.first:
            raise ValueError('--first and --previous exclude each other.')
        previous = previous_record(args.previous, args.nlctl) if args.previous else None
        images = {}
        if args.mode == 'make':
            if not args.bundle or not args.tag or not args.tag.startswith('v'):
                raise ValueError('make needs --bundle and a v<version> --tag.')
            if not previous and not args.first:
                raise ValueError('make needs --previous, or --first for the first release that can update itself.')
            record, images = make(previous, args.bundle, args.tag[1:], now, args.require_release,
                                  args.allow_prerelease)
        else:
            record = change(previous, args.mode, now, args.digest)
        # An unpublished retry must not retain an earlier signer's sidecar for different bytes.
        args.out.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=args.out) as tmp:
            work = Path(tmp)
            file = emit(record, images, work)
            subprocess.run([args.nlctl, 'sign', '--purpose', 'loader-update', '--key-env', args.key_env, file], check=True)
            subprocess.run([args.nlctl, 'verify', '--purpose', 'loader-update', file], check=True)
            for item in sorted(work.iterdir()):
                if item.suffix in ('.dll', '.json', '.sig'):
                    os.replace(item, args.out / item.name)
        return 0
    except (OSError, ValueError, KeyError, TypeError, zipfile.BadZipFile, subprocess.CalledProcessError) as exc:
        print('loader update release:', exc, file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main())
