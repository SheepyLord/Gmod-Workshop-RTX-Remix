"""Prepare and sign the four loader-update assets beside a trusted, locally built manual bundle."""
import argparse
from datetime import datetime, timedelta, timezone
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import sys
import zipfile

PROJECT = 'https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases'
DIGEST = re.compile(r'[0-9a-f]{64}')
NUMBER = r'(?:0|[1-9][0-9]*)'
VERSION = re.compile(rf'({NUMBER})\.({NUMBER})\.({NUMBER})(?:-([0-9A-Za-z-]+(?:\.[0-9A-Za-z-]+)*))?')
CAP = 16 << 20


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


def unique_object(pairs):
    result = dict(pairs)
    if len(result) != len(pairs):
        raise ValueError('Duplicate key in the update release policy.')
    return result


def policy_for(path, version):
    policy = json.loads(path.read_text(encoding='utf-8'), object_pairs_hook=unique_object)
    if set(policy) != {'sequence', 'disabled', 'revoked', 'known'}:
        raise ValueError('Unrecognised release policy.')
    seq = policy['sequence']
    if type(seq) is not int or not 0 < seq < 2**63 or type(policy['disabled']) is not bool:
        raise ValueError('Invalid update sequence or kill switch.')
    revoked = policy['revoked']
    if not isinstance(revoked, list) or any(not isinstance(h, str) or not DIGEST.fullmatch(h) for h in revoked) or len(set(revoked)) != len(revoked):
        raise ValueError('Invalid revoked digest list.')
    seen, hashes = set(), set()
    if not isinstance(policy['known'], list):
        raise ValueError('Expected a known release list.')
    for row in policy['known']:
        v = row['version']
        if set(row) != {'version','winmm','wsock32'} and not (v == '0.16.0' and set(row) == {'version','winmm'}):
            raise ValueError('Invalid known release fields.')
        pair = (row['winmm'], row.get('wsock32'))
        if any(not isinstance(row[k], str) or not DIGEST.fullmatch(row[k]) for k in row if k != 'version'):
            raise ValueError('Enroll the published DLL SHA-256 for known release ' + v + ' before signing.')
        if precedence(v) >= precedence(version) or v in seen or pair in hashes:
            raise ValueError('Duplicate or non-earlier known release.')
        seen.add(v)
        hashes.add(pair)
    return policy


def asset(name, data):
    return {'asset': name, 'size': len(data), 'sha256': hashlib.sha256(data).hexdigest()}


def prepare(bundle, version, policy, out, require_release=False):
    precedence(version)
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
            name = stem + '-' + name + '.dll'
            images[name] = image
            files[path] = asset(name, image)
    if len({f['sha256'] for f in files.values()}) != 2:
        raise ValueError('The bundle has two identical bootstrap images.')
    now = datetime.now(timezone.utc)
    stamp = lambda dt: dt.strftime('%Y-%m-%dT%H:%M:%SZ')
    record = dict(schema=1, issued=stamp(now), expires=stamp(now + timedelta(days=90)), **policy,
                  release=dict(version=version, url=PROJECT+'/tag/v'+version,
                               zip=asset(bundle.name, bundle.read_bytes()), files=files))
    raw = (json.dumps(record, indent=2) + '\n').encode('utf-8')
    if len(raw) > 65536:
        raise ValueError('The update record exceeds 64 KiB.')
    out.mkdir(parents=True, exist_ok=True)
    for name, data in images.items():
        (out/name).write_bytes(data)
    file = out/'loader-update.json'
    file.write_bytes(raw)
    return file


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('--bundle', type=Path, required=True)
    p.add_argument('--tag', required=True)
    p.add_argument('--out', type=Path, required=True)
    p.add_argument('--policy', type=Path, default=Path(__file__).with_name('loader-update-policy.json'))
    p.add_argument('--nlctl', type=Path, required=True)
    p.add_argument('--key-env', default='NL_LOADER_UPDATE_KEY')
    p.add_argument('--require-release', action='store_true')
    args = p.parse_args(argv)
    try:
        if not os.environ.get(args.key_env):
            raise ValueError('The loader-update signing secret is missing. No release was signed.')
        if not args.tag.startswith('v'):
            raise ValueError('Expected a v<version> tag.')
        version = args.tag[1:]
        policy = policy_for(args.policy, version)
        # An unpublished retry must not retain an earlier signer's sidecar for different bytes.
        from tempfile import TemporaryDirectory
        args.out.mkdir(parents=True, exist_ok=True)
        with TemporaryDirectory(dir=args.out) as tmp:
            work = Path(tmp)
            file = prepare(args.bundle, version, policy, work, args.require_release)
            subprocess.run([args.nlctl, 'sign', '--purpose', 'loader-update', '--key-env', args.key_env, file], check=True)
            subprocess.run([args.nlctl, 'verify', '--purpose', 'loader-update', file], check=True)
            for item in sorted(work.iterdir()):
                if item.suffix in ('.dll','.json','.sig'):
                    os.replace(item,args.out/item.name)
        return 0
    except (OSError, ValueError, KeyError, TypeError, zipfile.BadZipFile, subprocess.CalledProcessError) as exc:
        print('loader update release:', exc, file=sys.stderr)
        return 1


if __name__ == '__main__':
    sys.exit(main())
