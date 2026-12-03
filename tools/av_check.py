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

    python tools/av_check.py out/dist/gmod-native-loader-1.0.5+abcdef0.zip out/build/win64-release/loader/proxy/wsock32.dll
    python tools/av_check.py --copy --web-url https://github.com/<owner>/<repo>/releases/download/v1.0.5/x.zip --wait 600 <folder>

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
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
SCANNER_NAMES = ('MpCmdRun.exe',)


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
    args = parser.parse_args(argv)
    mpcmdrun = scanner()
    if not mpcmdrun:
        print('av_check: Windows Defender\'s MpCmdRun.exe was not found; nothing was checked.', file=sys.stderr)
        return 2
    try:
        files = files_of(args.paths)
    except FileNotFoundError as missing:
        print(f'av_check: no such file or folder: {missing}', file=sys.stderr)
        return 2
    if not files:
        print('av_check: no files to check.', file=sys.stderr)
        return 2
    began = dt.datetime.now(dt.timezone.utc) - dt.timedelta(seconds=2)
    checked: list[Path] = files
    if args.copy:
        folder = REPO / 'out' / 'av' / dt.datetime.now().strftime('%Y%m%d-%H%M%S')
        folder.mkdir(parents=True)
        checked = []
        for index, file in enumerate(files):
            copy = folder / f'{index:02d}' / file.name
            copy.parent.mkdir()
            shutil.copyfile(file, copy)
            if args.web_url:
                mark_downloaded(copy, args.web_url)
            checked.append(copy)
    for file in checked:  # an ordinary read: real-time protection scans a file when it is opened
        file.read_bytes()
    if args.wait > 0:
        time.sleep(args.wait)
    report = {'scanner': str(mpcmdrun), 'began': began.isoformat(), 'files': []}
    clean = True
    for file in checked:
        if not file.exists():  # real-time protection removed it after the read
            result = {'clean': False, 'threats': ['removed by real-time protection'], 'exit': None, 'detail': []}
        else:
            result = scan(mpcmdrun, file)
        sha256 = hashlib.sha256(file.read_bytes()).hexdigest() if file.exists() else ''
        report['files'].append({'file': str(file), 'sha256': sha256, **result})
        clean = clean and result['clean']
    report['detections'] = matching_detections(detections(), began, [file.name for file in checked])
    clean = clean and not report['detections']
    report['clean'] = clean
    for item in report['files']:
        verdict = 'clean' if item['clean'] else 'DETECTED ' + ', '.join(item['threats'] or ['(no verdict)'])
        print(f"{verdict:<12} {item['file']}  sha256 {item['sha256'] or '-'}")
    for found in report['detections']:
        print(f"DETECTION   {found['threat_id']} at {found['time']}: {' | '.join(found['resources'])[:300]}")
    print('av_check: ' + ('every file clean' if clean else 'Windows Defender reports a file: do not release it'))
    if args.json:
        args.json.parent.mkdir(parents=True, exist_ok=True)
        args.json.write_text(json.dumps(report, indent=2), encoding='utf-8')
    return 0 if clean else 1


if __name__ == '__main__':
    sys.exit(main())
