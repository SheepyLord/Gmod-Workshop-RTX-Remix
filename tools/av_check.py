"""The local antivirus check of a loader release: Windows Defender on this computer, before a release is announced.

Loader 1.0.4's wsock32.dll passed every test and was released; minutes later Defender's cloud took it for a trojan
(Trojan:Win32/Tecabans.ST!cl) and removed it from players' games. The user, 2026-12-03: "In the future, we should make
the loader pass local AV test." This tool is that test (ADR 0324, docs/releases/README.md).

For each file given (a folder: every file in it), it can first make a copy in a fresh folder under out/av/, marked as
downloaded from the web the way a browser marks a download (the Zone.Identifier stream), and read it, so that Defender's
real-time protection and its cloud see it as they see a player's download. It then scans each file with Defender's
command-line scanner (MpCmdRun.exe -Scan -ScanType 3 -File <file> -DisableRemediation: nothing is removed or
quarantined, exclusions are ignored, archives are scanned), and reads Defender's detections since the check began for
any that name the files. It changes no Defender setting and adds no exclusion.

A .zip or .gma is also unpacked, the way a player's unzip or the loader's deployment unpacks it, into a fresh folder
under out/av/, and the unpacked files are scanned too, each tree in one scanner run (the user, 2026-12-14: "The virus
scan should be done to the .gma, and the unpacked gma for a workshop release. If for loader update, the .zip and
unzipped zip should also be scanned."). With --web-url the unpacked files carry the same mark, as an unzip of a
browser download does. --remove-copies deletes the copies and unpacked trees once every file is clean (an RTX package
unpacks to several GB); after a detection they are always kept.

    python tools/av_check.py out/dist/gmod-native-loader-1.0.5+abcdef0.zip out/build/win64-release/loader/proxy/wsock32.dll
    python tools/av_check.py --copy --web-url https://github.com/<owner>/<repo>/releases/download/v1.0.5/x.zip --wait 600 <folder>
    python tools/av_check.py --copy --wait 300 --remove-copies out/workshop/<package>.gma

Exit codes: 0 every file clean, 1 a detection, 2 usage or no scanner. Documented in av_check.py.md.
"""
from __future__ import annotations

import argparse
import datetime as dt
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys
import time
import zipfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
SCANNER_NAMES = ('MpCmdRun.exe',)
ARCHIVES = ('.zip', '.gma')
CHUNK = 8 << 20


def scanner() -> Path | None:
    """Defender's command-line scanner: the platform's newest copy, else the one in Program Files."""
    found: list[Path] = []
    platform = Path(os.environ.get('ProgramData', r'C:\ProgramData')) / 'Microsoft/Windows Defender/Platform'
    if platform.is_dir():
        for folder in sorted(platform.iterdir(), key=lambda p: p.name, reverse=True):
            if (folder / 'MpCmdRun.exe').is_file():
                found.append(folder / 'MpCmdRun.exe')
    program = Path(os.environ.get('ProgramFiles', r'C:\Program Files')) / 'Windows Defender/MpCmdRun.exe'
    if program.is_file():
        found.append(program)
    return found[0] if found else None


def parse_scan(output: str, code: int) -> dict:
    """What one MpCmdRun scan said: {'clean': bool, 'threats': [names], 'detail': last lines}.

    A clean file prints "... found no threats." and exits 0. A detection prints "found N threats" and a list of
    "Threat : <name>" lines, and exits 2. Anything else (an error, a scan that did not finish) is not clean.
    """
    threats = [m.group(1).strip() for m in re.finditer(r'^\s*Threat\s*:\s*(.+?)\s*$', output, re.MULTILINE)]
    clean = code == 0 and re.search(r'found no threats\.?\s*$', output, re.MULTILINE | re.IGNORECASE) is not None and not threats
    lines = [line for line in output.splitlines() if line.strip()]
    return {'clean': clean, 'threats': threats, 'exit': code, 'detail': lines[-6:]}


def scan(mpcmdrun: Path, file: Path) -> dict:
    done = subprocess.run([str(mpcmdrun), '-Scan', '-ScanType', '3', '-File', str(file), '-DisableRemediation'],
                          capture_output=True, text=True, errors='replace', timeout=600)
    return parse_scan(done.stdout + done.stderr, done.returncode)


def parse_tree_scan(output: str, code: int) -> dict:
    """One scan of a whole folder: parse_scan's verdict plus the files its threat list names ("file : <path>")."""
    result = parse_scan(output, code)
    result['files'] = [m.group(1).strip() for m in re.finditer(r'^\s*file\s*:\s*(.+?)\s*$', output, re.MULTILINE)]
    return result


def scan_tree(mpcmdrun: Path, folder: Path) -> dict:
    """Every file below a folder in one scanner run: thousands of files scan in minutes instead of one run each."""
    done = subprocess.run([str(mpcmdrun), '-Scan', '-ScanType', '3', '-File', str(folder), '-DisableRemediation'],
                          capture_output=True, text=True, errors='replace', timeout=7200)
    return parse_tree_scan(done.stdout + done.stderr, done.returncode)


def unpack(archive: Path, into: Path) -> list[Path]:
    """A .zip as a player's unzip writes it, or a .gma as the loader's deployment and the game's mount read it (gmapack's
    extraction, which refuses unsafe names and checks the CRCs), into a new folder. Returns the files written."""
    if archive.suffix.lower() == '.gma':
        done = subprocess.run([sys.executable, '-I', str(REPO / 'tools' / 'gmapack' / 'gmapack.py'), 'extract', '--file',
                               str(archive), '--out', str(into), '--quiet'],
                              capture_output=True, text=True, errors='replace')
        if done.returncode:
            raise ValueError(f'gmapack could not unpack {archive.name}: ' + (done.stdout + done.stderr).strip()[-300:])
        return sorted(p for p in into.rglob('*') if p.is_file())
    written: list[Path] = []
    into.mkdir(parents=True)
    with zipfile.ZipFile(archive) as bundle:
        for info in bundle.infolist():
            if info.is_dir():
                continue
            name = info.filename.replace('\\', '/')
            parts = name.split('/')
            if name.startswith('/') or ':' in name or any(part in ('', '.', '..') for part in parts):
                raise ValueError(f'unsafe name in {archive.name}: {info.filename!r}')
            target = into.joinpath(*parts)
            target.parent.mkdir(parents=True, exist_ok=True)
            with bundle.open(info) as source, open(target, 'wb') as sink:
                shutil.copyfileobj(source, sink, CHUNK)
            written.append(target)
    return written


def read_through(file: Path) -> None:
    """An ordinary read in pieces: real-time protection scans a file when it is opened, and a package is GBs."""
    with open(file, 'rb') as stream:
        while stream.read(CHUNK):
            pass


def sha256_of(file: Path) -> str:
    digest = hashlib.sha256()
    with open(file, 'rb') as stream:
        for block in iter(lambda: stream.read(CHUNK), b''):
            digest.update(block)
    return digest.hexdigest()


def _when(value) -> dt.datetime | None:
    """A detection's time as Windows PowerShell's ConvertTo-Json writes it ("/Date(<ms>)/"), or ISO text."""
    if isinstance(value, str):
        match = re.search(r'/Date\((-?\d+)', value)
        if match:
            return dt.datetime.fromtimestamp(int(match.group(1)) / 1000, tz=dt.timezone.utc)
        try:
            parsed = dt.datetime.fromisoformat(value.replace('Z', '+00:00'))
            return parsed if parsed.tzinfo else parsed.replace(tzinfo=dt.timezone.utc)
        except ValueError:
            return None
    if isinstance(value, dict) and 'value' in value:
        return _when(value['value'])
    return None


def matching_detections(records, since: dt.datetime, names: list[str]) -> list[dict]:
    """Defender's detections since `since` whose resources name one of `names` (file names, compared without case)."""
    wanted = [name.lower() for name in names if name]
    found = []
    for record in records if isinstance(records, list) else [records] if records else []:
        if not isinstance(record, dict):
            continue
        when = _when(record.get('InitialDetectionTime'))
        resources = record.get('Resources') or []
        if isinstance(resources, str):
            resources = [resources]
        text = ' | '.join(str(item) for item in resources).lower()
        if when is not None and when >= since and any(name in text for name in wanted):
            found.append({'threat_id': record.get('ThreatID'), 'time': when.isoformat(),
                          'resources': [str(item) for item in resources]})
    return found


def detections() -> list:
    """Defender's recorded detections (Get-MpThreatDetection), or [] when they cannot be read."""
    command = 'Get-MpThreatDetection | Select-Object ThreatID, InitialDetectionTime, Resources | ConvertTo-Json -Depth 4'
    try:
        done = subprocess.run(['powershell', '-NoProfile', '-NonInteractive', '-Command', command],
                              capture_output=True, text=True, errors='replace', timeout=120)
    except (OSError, subprocess.TimeoutExpired):
        return []
    try:
        value = json.loads(done.stdout) if done.stdout.strip() else []
    except json.JSONDecodeError:
        return []
    return value if isinstance(value, list) else [value]


def files_of(paths: list[Path]) -> list[Path]:
    out = []
    for path in paths:
        if path.is_dir():
            out.extend(sorted(p for p in path.rglob('*') if p.is_file()))
        elif path.is_file():
            out.append(path)
        else:
            raise FileNotFoundError(path)
    return out


def mark_downloaded(file: Path, url: str) -> None:
    """The mark a browser leaves on a download (Mark of the Web): the Zone.Identifier stream, Internet zone."""
    with open(str(file) + ':Zone.Identifier', 'w', encoding='ascii', newline='\r\n') as stream:
        stream.write(f'[ZoneTransfer]\nZoneId=3\nReferrerUrl={url}\nHostUrl={url}\n')


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description='Scan release files with Windows Defender, nothing removed.')
    parser.add_argument('paths', nargs='+', type=Path, help='files or folders to check')
    parser.add_argument('--copy', action='store_true', help='check copies in a fresh folder under out/av/ instead')
    parser.add_argument('--web-url', default='', help='with --copy: mark each copy as downloaded from this address')
    parser.add_argument('--wait', type=int, default=0, help='seconds to wait after reading the files, before the scans')
    parser.add_argument('--json', type=Path, help='also write the report here')
    parser.add_argument('--remove-copies', action='store_true',
                        help='delete the copies and unpacked archives once every file is clean (kept after a detection)')
    args = parser.parse_args(argv)
    mpcmdrun = scanner()
    if not mpcmdrun:
        print('av_check: Windows Defender\'s MpCmdRun.exe was not found; nothing was checked.', file=sys.stderr)
        return 2
    # Defender's service resolves a path in its own folder, so a relative path is never found there (hr 0x80508023,
    # which the scan reports as not clean): every path is made absolute first.
    try:
        files = files_of([path.resolve() for path in args.paths])
    except FileNotFoundError as missing:
        print(f'av_check: no such file or folder: {missing}', file=sys.stderr)
        return 2
    if not files:
        print('av_check: no files to check.', file=sys.stderr)
        return 2
    began = dt.datetime.now(dt.timezone.utc) - dt.timedelta(seconds=2)
    checked: list[Path] = files
    work = None
    if args.copy or any(file.suffix.lower() in ARCHIVES for file in files):
        work = REPO / 'out' / 'av' / dt.datetime.now().strftime('%Y%m%d-%H%M%S')
        work.mkdir(parents=True)
    if args.copy:
        checked = []
        for index, file in enumerate(files):
            copy = work / f'{index:02d}' / file.name
            copy.parent.mkdir()
            shutil.copyfile(file, copy)
            if args.web_url:
                mark_downloaded(copy, args.web_url)
            checked.append(copy)
    trees = []
    for index, file in enumerate(checked):
        if file.suffix.lower() not in ARCHIVES:
            continue
        folder = work / f'{index:02d}' / (file.name + '.unpacked')
        try:
            written = unpack(file, folder)
        except (OSError, ValueError, zipfile.BadZipFile) as error:
            print(f'av_check: {error}', file=sys.stderr)
            return 2
        if args.web_url:
            for item in written:
                mark_downloaded(item, args.web_url)
        trees.append({'archive': file, 'folder': folder, 'written': written})
    for file in checked + [item for tree in trees for item in tree['written']]:
        read_through(file)  # an ordinary read: real-time protection scans a file when it is opened
    if args.wait > 0:
        time.sleep(args.wait)
    report = {'scanner': str(mpcmdrun), 'began': began.isoformat(), 'files': [], 'trees': []}
    clean = True
    for file in checked:
        if not file.exists():  # real-time protection removed it after the read
            result = {'clean': False, 'threats': ['removed by real-time protection'], 'exit': None, 'detail': []}
        else:
            result = scan(mpcmdrun, file)
        sha256 = sha256_of(file) if file.exists() else ''
        report['files'].append({'file': str(file), 'sha256': sha256, **result})
        clean = clean and result['clean']
    for tree in trees:
        removed = [str(item) for item in tree['written'] if not item.exists()]
        result = scan_tree(mpcmdrun, tree['folder'])
        detected = sorted(set(result.pop('files')) | set(removed))
        tree_clean = result['clean'] and not removed
        if removed:
            result['threats'] = result['threats'] + ['removed by real-time protection']
        report['trees'].append({'archive': str(tree['archive']), 'folder': str(tree['folder']),
                                'file_count': len(tree['written']), 'detected_files': detected,
                                **result, 'clean': tree_clean})
        clean = clean and tree_clean
    report['detections'] = matching_detections(
        detections(), began, [file.name for file in checked] + [str(tree['folder']) for tree in trees])
    clean = clean and not report['detections']
    report['clean'] = clean
    for item in report['files']:
        verdict = 'clean' if item['clean'] else 'DETECTED ' + ', '.join(item['threats'] or ['(no verdict)'])
        print(f"{verdict:<12} {item['file']}  sha256 {item['sha256'] or '-'}")
    for item in report['trees']:
        verdict = 'clean' if item['clean'] else 'DETECTED ' + ', '.join(item['threats'] or ['(no verdict)'])
        print(f"{verdict:<12} {item['folder']}  ({item['file_count']} files unpacked from {Path(item['archive']).name})")
        for found in item['detected_files']:
            print(f"    detected: {found}")
    for found in report['detections']:
        print(f"DETECTION   {found['threat_id']} at {found['time']}: {' | '.join(found['resources'])[:300]}")
    print('av_check: ' + ('every file clean' if clean else 'Windows Defender reports a file: do not release it'))
    if args.json:
        args.json.parent.mkdir(parents=True, exist_ok=True)
        args.json.write_text(json.dumps(report, indent=2), encoding='utf-8')
    if clean and args.remove_copies and work is not None:
        shutil.rmtree(work, ignore_errors=True)
        print(f'av_check: removed the copies in {work}')
    return 0 if clean else 1


if __name__ == '__main__':
    sys.exit(main())
