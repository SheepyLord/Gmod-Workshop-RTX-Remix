# av_check.py

The local antivirus check of a loader release: Windows Defender on this computer looks at the release's files before
the release is announced or put into the RTX package ([ADR 0324](../docs/decisions/0324-wsock32-forwards-and-winmm-starts-the-loader.md)).

Loader 1.0.4's `wsock32.dll` passed every test and was released on 2026-12-03; minutes later Defender's cloud reported
it as `Trojan:Win32/Tecabans.ST!cl` and removed it from players' games. The user asked the same day: "In the future, we
should make the loader pass local AV test." This is that test. It is one step of the release
([docs/releases/README.md](../docs/releases/README.md)): on the candidate bundle before the tag, and on the files the
release published before the release is marked latest and imported into the package.

## Usage

```powershell
python tools\av_check.py out\dist\gmod-native-loader-1.0.5+abcdef0.zip out\build\win64-release\loader\proxy\wsock32.dll
python tools\av_check.py --copy --web-url https://github.com/<owner>/<repo>/releases/download/v1.0.5/<asset> --wait 600 <folder>
```

| Argument | Meaning |
|---|---|
| `paths` | Files or folders (every file in a folder, recursively). A zip is scanned with what it holds. |
| `--copy` | Check copies in a fresh folder `out\av\<time>\NN\<name>` instead of the files themselves. |
| `--web-url URL` | With `--copy`: mark each copy as downloaded from this address, the `Zone.Identifier` stream a browser writes (Internet zone). Defender's real-time protection and cloud then treat it as a player's download. |
| `--wait SECONDS` | Wait after reading the files and before the scans, so that a cloud verdict that comes later is seen. |
| `--json FILE` | Also write the report as JSON. |

## What it does

1. Reads every file once (real-time protection scans a file when it is opened).
2. Waits `--wait` seconds.
3. Scans each file with Defender's command-line scanner, `MpCmdRun.exe -Scan -ScanType 3 -File <file> -DisableRemediation`:
   nothing is removed or quarantined, exclusions are ignored and archives are scanned. A file that real-time
   protection removed in the meantime counts as detected.
4. Reads Defender's detections (`Get-MpThreatDetection`) since the check began and keeps those whose resources name one
   of the files.

It prints one line per file (`clean` or `DETECTED <threat>`, the path, the SHA-256) and one per detection.

## Side effects

- With `--copy`, a new folder under `out\av\`.
- Defender may upload a file it does not know to Microsoft (automatic sample submission), and a detection raises
  Defender's alert on this computer: run it only with the user's agreement to test the files against Defender. It
  changes no Defender setting and adds no exclusion (AGENTS.md: never).

## Exit codes

| Code | Meaning |
|---|---|
| 0 | Every file clean, no detection. |
| 1 | A detection: do not release or package the file. |
| 2 | Usage: no such file, no files, or Defender's `MpCmdRun.exe` not found. |

Tests: [tools/tests/test_av_check.py](tests/test_av_check.py.md) (the scanner's output and the detection records,
without Defender).
