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


def make(previous, bundle, version, now, require_release=False, allow_prerelease=False, earlier=()):
    """A new release's record: the previous record's history plus the previous release's own pair.

    `earlier`: verified records of older releases whose pair the history lacks (a record made as the first one drops
    the releases before it; loader 1.0.5's did). A player who installed one of them by hand has no install receipt, so
    their loader finds its own release only in `known`: without it, it is offered nothing."""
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
    for record in earlier:
        before = record['release']['version']
        if precedence(before) >= precedence(version):
            raise ValueError('An earlier release named with --known is not older than this one: ' + before)
        revoked = check_digests(list(dict.fromkeys(revoked + list(record['revoked']))))
        if any(row['version'] == before for row in known):
            continue
        pair = record['release']['files']
        known.append(dict(version=before, winmm=pair['bin/win64/winmm.dll']['sha256'],
                          wsock32=pair['bin/win64/wsock32.dll']['sha256']))
    seen = set()
    for row in known:
        if set(row) != {'version', 'winmm', 'wsock32'} or row['version'] in seen:
            raise ValueError('The previous record has an invalid known release.')
        check_digests([row['winmm'], row['wsock32']])
        seen.add(row['version'])
    known.sort(key=lambda row: precedence(row['version']))  # oldest first, as a record continued each time lists them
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


# ADR 0323: the RTX package carries the latest release's record, signature and two DLLs as payload, in the fixes
# part under loader/ (native/payload/loader/ in the package). Only a released loader is ever imported there.
RECORD = 'loader-update.json'
PART, FOLDER = 'fixes', 'loader'
RECORD_CAP, SIDECAR_CAP = 64 * 1024, 8192


MIN_VALIDITY = timedelta(days=30)  # a record carried by the package must stay valid for at least this long


def delivered_name(name):
    """The four names a delivered update may have (the loader's own rule, update_package.h)."""
    if name in (RECORD, RECORD + '.sig'):
        return True
    match = re.fullmatch(r'gmod-native-loader-(.+)-(winmm|wsock32)\.dll', name)
    if not match:
        return False
    try:
        precedence(match[1])
        return True
    except ValueError:
        return False


def delivered_files(folder, require_release=True):
    """The release's four files in `folder`, checked against the record: {name: bytes}. Nothing else may be there.

    The signature is checked by check_published (with nlctl and the key table), not here."""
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
        if 'NATIVE_LOADER_TEST_HOOKS'.encode('utf-16-le') in data:
            raise ValueError(asset + ' is a test build.')
        if require_release and 'NATIVE_LOADER_RELEASE_BUILD'.encode('utf-16-le') not in data:
            raise ValueError(asset + ' is not a release build.')
        files[asset] = data
    if names != sorted(files):
        raise ValueError('The release folder must hold exactly the record, its signature and the two DLLs: ' +
                         ', '.join(sorted(set(names) ^ set(files))))
    return files


def release_update_keys(table=None):
    """The ids of the release keys project_keys.inc enrolls for loader-update (the table package_loader.py reads)."""
    table = table if table is not None else (Path(__file__).resolve().parents[1] /
                                             'loader/core/src/project_keys.inc').read_text(encoding='ascii')
    ids = set()
    for line in table.splitlines():
        match = re.fullmatch(r'\s*NL_KEY\("([^"]+)",\s*(both|render_recipes|loader_update),\s*"[^"]+",\s*(development|release)\)\s*',
                             line)
        if match and match[3] == 'release' and match[2] in ('both', 'loader_update'):
            ids.add(match[1])
    return ids


def signer(record_file, nlctl):
    """The key that signed the record, as the given nlctl verifies it for loader-update; raises when it does not."""
    done = subprocess.run([str(nlctl), 'verify', '--purpose', 'loader-update', str(record_file)], capture_output=True,
                          text=True, timeout=30)
    match = re.search(r'Verified by (\S+)', done.stdout)
    if done.returncode or not match:
        raise ValueError('The release record\'s signature does not verify for loader-update.')
    return match[1]


def check_published(folder, nlctl, table=None, now=None, require_release=True):
    """A published release as the package may carry it: the four files, a record a release key for loader-update
    signed, two release DLLs the record names, and at least 30 days of validity left. Returns {name: bytes}."""
    files = delivered_files(folder, require_release)
    key = signer(Path(folder) / RECORD, nlctl)
    if key not in release_update_keys(table):
        raise ValueError('The release record is signed by ' + key + ', not by a release key for loader-update.')
    record = json.loads(files[RECORD].decode('utf-8'))
    expires = datetime.strptime(record['expires'], '%Y-%m-%dT%H:%M:%SZ').replace(tzinfo=timezone.utc)
    if expires - (now or datetime.now(timezone.utc)) < MIN_VALIDITY:
        raise ValueError('The release record expires on ' + record['expires'] + ': renew it before it is carried.')
    return files


def nlctl_tier(nlctl):
    """The tier of the key table linked into an nlctl (release, development), or None for any other build."""
    import package_loader
    try:
        return package_loader.linked_table(Path(nlctl).read_bytes())[0]
    except (package_loader.BundleError, OSError):
        return None


def import_release(folder, nlctl, packages=None, require_release=True, table=None, now=None):
    """Check a published release's files and store them as the package's delivered update, replacing the last."""
    import inputs
    if require_release and nlctl_tier(nlctl) != 'release':
        raise ValueError('Import with a release build\'s nlctl: this one does not carry the release key table.')
    scratch = Path(__file__).resolve().parents[1] / 'out/tmp'
    scratch.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=scratch) as tmp:
        stage = Path(tmp) / FOLDER
        stage.mkdir()
        for item in Path(folder).iterdir():  # the staged copy is what is checked and stored (one read)
            if item.is_file():
                (stage / item.name).write_bytes(item.read_bytes())
        check_published(stage, nlctl, table, now, require_release)
        kwargs = {'packages': packages} if packages else {}
        return inputs.import_files(PART, [(stage, FOLDER)], [], None, True, log=lambda *_: None, **kwargs)


def check_packaged(packages=None, nlctl=None, table=None, require_release=True):
    """The gate's check of the stored delivered update (packages/fixes/loader/): whatever is there, by whatever route it
    came, must be a published release as check_published demands. Returns how many files it checked (0: none)."""
    import inputs
    packages = Path(packages) if packages else inputs.PACKAGES
    index = packages / PART / 'files.json'
    if not index.exists():
        return 0
    stored = [rel for rel in json.loads(index.read_text(encoding='utf-8'))['files'] if rel.startswith(FOLDER + '/')]
    if not stored:
        return 0
    if not nlctl:
        raise ValueError('build nlctl to check the delivered loader update in packages/fixes/loader/')
    scratch = Path(__file__).resolve().parents[1] / 'out/tmp'
    scratch.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=scratch) as tmp:
        inputs.extract(PART, FOLDER + '/', Path(tmp), packages=packages)
        check_published(tmp, nlctl, table, require_release=require_release)
    return len(stored)


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('mode', choices=MODES)
    p.add_argument('--out', type=Path)
    p.add_argument('--release', type=Path, help='import: a folder holding a published release\'s record, signature and DLLs')
    p.add_argument('--nlctl', type=Path, required=True)
    p.add_argument('--key-env', default='NL_LOADER_UPDATE_KEY')
    p.add_argument('--previous', type=Path, help='folder with the published loader-update.json and its .sig')
    p.add_argument('--first', action='store_true', help='make: no earlier release can update itself')
    p.add_argument('--known', type=Path, action='append', default=[],
                   help='make: a folder with an older release\'s own published record and its .sig (repeatable); '
                        'its DLLs stay known to the new record when the previous record\'s history lacks them')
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
        if args.known and args.mode != 'make':
            raise ValueError('--known is for make.')
        earlier = [previous_record(folder, args.nlctl) for folder in args.known]
        images = {}
        if args.mode == 'make':
            if not args.bundle or not args.tag or not args.tag.startswith('v'):
                raise ValueError('make needs --bundle and a v<version> --tag.')
            if not previous and not args.first:
                raise ValueError('make needs --previous, or --first for the first release that can update itself.')
            record, images = make(previous, args.bundle, args.tag[1:], now, args.require_release,
                                  args.allow_prerelease, earlier)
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
