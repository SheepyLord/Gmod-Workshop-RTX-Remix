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
| `paths` | Files or folders (every file in a folder, recursively). A `.zip` or `.gma` among them is also unpacked and its files scanned (below). A relative path is made absolute first: Defender's service resolves a path in its own folder, so a relative one was never found there (`hr = 0x80508023`, reported as `DETECTED (no verdict)`; seen on 2026-12-21). |
| `--copy` | Check copies in a fresh folder `out\av\<time>\NN\<name>` instead of the files themselves. |
| `--web-url URL` | With `--copy`: mark each copy as downloaded from this address, the `Zone.Identifier` stream a browser writes (Internet zone). Defender's real-time protection and cloud then treat it as a player's download. |
| `--wait SECONDS` | Wait after reading the files and before the scans, so that a cloud verdict that comes later is seen. |
| `--json FILE` | Also write the report as JSON (`files`, `trees`, `detections`). |
| `--remove-copies` | Once every file is clean, delete the check's folder under `out\av\` (copies and unpacked trees: an RTX package unpacks to several GB). After a detection it is always kept as evidence. |

## What it does

1. Unpacks every `.zip` and `.gma` it checks (the copy, with `--copy`) into `out\av\<time>\NN\<name>.unpacked\`: a zip
   as a player's unzip writes it (a name that would leave the folder, an absolute name or a drive refuses the whole
   check, exit 2), a `.gma` through [`gmapack`](gmapack/gmapack.py.md)'s extraction, which refuses unsafe names and
   checks the CRCs, as the loader's deployment and the game's mount read the archive (it also writes the header back
   as `addon.json`). With `--web-url` the unpacked files carry the same mark, as an unzip of a browser download does.
   The user, 2026-12-14: "The virus scan should be done to the .gma, and the unpacked gma for a workshop release. If
   for loader update, the .zip and unzipped zip should also be scanned."
2. Reads every file once, the unpacked ones too, in 8 MiB pieces (real-time protection scans a file when it is opened).
3. Waits `--wait` seconds.
4. Scans each file given with Defender's command-line scanner, `MpCmdRun.exe -Scan -ScanType 3 -File <file>
   -DisableRemediation`: nothing is removed or quarantined, exclusions are ignored and archives are scanned. Each
   unpacked tree is scanned in **one** run of the scanner on its folder, so an RTX package's thousands of files take
   minutes, and the files its threat list names (`file : <path>`) are reported. A file that real-time protection
   removed in the meantime counts as detected.
5. Reads Defender's detections (`Get-MpThreatDetection`) since the check began and keeps those whose resources name one
   of the files given or an unpacked tree's folder.

It prints one line per file (`clean` or `DETECTED <threat>`, the path, the SHA-256), one per unpacked tree (its folder,
its number of files, the archive it came from, and any file found in it) and one per detection.

## Side effects

- With `--copy`, or when an archive is unpacked, a new folder under `out\av\` (removed after a clean check with
  `--remove-copies`).
- Defender may upload a file it does not know to Microsoft (automatic sample submission), and a detection raises
  Defender's alert on this computer: run it only with the user's agreement to test the files against Defender. It
  changes no Defender setting and adds no exclusion (AGENTS.md: never).

## Exit codes

| Code | Meaning |
|---|---|
| 0 | Every file clean, no detection. |
| 1 | A detection: do not release or package the file. |
| 2 | Usage: no such file, no files, or Defender's `MpCmdRun.exe` not found. |

Tests: [tools/tests/test_av_check.py](tests/test_av_check.py.md) (the scanner's output, a folder scan's file list, the
detection records, a zip unpacked and an unsafe one refused, a `.gma` unpacked; without Defender).
