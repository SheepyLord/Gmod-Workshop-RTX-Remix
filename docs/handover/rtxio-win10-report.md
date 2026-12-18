# RTX on Windows 10 again: the runtime update's RTX IO library (2026-12-18)

The user relayed a player's report after the uploads of 2026-12-17 and 2026-12-18: from that day RTX no longer
started. The main menu showed the blue RTX Remix diagnostics panel and nothing of RTX, Alt+X did nothing, and deleting
and re-downloading, subscribing again, older and newer loaders, copying the files by hand and switching between the
x86-64 and the default branch changed nothing. The decision is
[ADR 0423](../decisions/0423-the-runtime-ships-rtx-io-7-so-windows-10-can-load-it.md).

## What the report says

- The diagnostics panel is the loader's own (`loader/proxy/ui/mainmenu.js`, compiled into `winmm.dll`): the loader ran.
- Alt+X is the runtime's menu: the runtime did not run. Nothing of the RTX package showed, so the loader started the
  game without RTX: the package's add-ons are hidden in such a start.
- Both branches, every loader and a fresh download behave the same: the cause is in what every start shares, the
  package, and it came with an upload.

## The cause

The upload of 2026-12-18 (00:16 UTC, `0.0.0-dev.20261218001514+b6db1972`) carried the runtime merged with NVIDIA's
dxvk-remix `main` of 2026-12-17 (ADR 0420) and, as that merge decided, the libraries the new `d3d9.dll` links. Their
imports, compared with the upload of 2026-12-16 (`55a2e1ba`) for all 67 native files in `packages/`:

| File | New imports | On Windows 10 |
|---|---|---|
| `runtime/files/rtxio.dll` (RTX IO 0.6.39557084, NVIDIA's bump of 2026-12-02) | `kernel32` `CreateIoRing`, `SubmitIoRing`, `CloseIoRing`, `PopIoRingCompletion`, `BuildIoRingReadFile`, `BuildIoRingRegisterBuffers`, `QueryIoRingCapabilities` | **Missing**: Microsoft documents each with "Minimum supported client: Windows Build 22000" |
| `runtime/files/d3d9.dll` | `PssCaptureSnapshot` and two more `Pss*`, `HeapLock`, `HeapUnlock`, `TryAcquireSRWLockExclusive`, `DuplicateHandle`, `GetProcessHeap`, `dbghelp` `MiniDumpWriteDump` | Present (Windows 8.1 and older) |
| The Model Hotloader's natives (physical fingers, ADR 0419) | `msvcp140` `_Lock_shared_ptr_spin_lock`, `_Unlock_shared_ptr_spin_lock`, CRT `atan2` | Present |

`d3d9.dll` imports ten `rtxio.dll` functions statically, so on Windows 10 Windows refuses `rtxio.dll` and with it the
runtime (error 127, `ERROR_PROC_NOT_FOUND`). The loader logs `runtime LoadLibraryExW failed (Windows error 127)`
(`loader/proxy/runtime.cpp`) and continues the start without RTX, which is what the player saw. Every check of the merge
ran on this machine's Windows 11 (build 26300), where those functions exist. The panel says nothing of the failure:
the reason is only in the loader's log and `status.json`.

## The fix

- **RTX IO 7's `rtxio.dll` is back in the runtime part** (packman `rtx-remix-rtxio` `7`, SHA-256 `5f9dfce5...4409`,
  the file shipped from 2026-10-29 to 2026-12-17, imported with `tools\inputs.py import runtime --file`; its stored xz is
  byte for byte the earlier one, so Git LFS stores nothing new). It exports the ten functions the new `d3d9.dll`
  imports; both report RTX IO 0.6; 0.6.39557084's `rtxio.h` only drops RTX IO 7's encryption declarations, and
  `rtxioVulkan.h` is the same. The runtime calls RTX IO only with `rtx.io.enabled`, which the classic defaults keep off.
- **`tools/windows_imports.py`** reads PE import tables (static and delay-load) and names imports of functions
  Microsoft documents for Windows 11 only. `package_workshop.py` runs it over every combined package: a static one
  stops the build ("Windows 10 cannot load ..."), a delay-loaded one is a warning.
- **`package.yml` keeps the packaged `rtxio.dll`** (`--keep-packaged runtime/files/rtxio.dll`), since its runtime build
  fetches 0.6.39557084 again; `runtime/README.md` says to import a runtime build without its `rtxio.dll`. The
  option did not do that yet: `inputs.unpack` used a file the build provided whatever `--keep-packaged` said (the
  option only excused a file the build lacked), and GitHub's collector copies every indexed runtime file from its
  build. A kept file now comes from `packages/` either way (`test_inputs.py`); without that, the release build would
  have stopped at the new check.

## Checks

- `tools/tests/test_windows_imports.py`: synthetic PE images (static, delay-load, 32-bit, API set, other DLLs, files
  that are not PE images), the combine refusal and warning, and the stored `rtxio.dll`; the package, fixes, recipe and
  inputs suites unchanged.
- The package built from the branch: see the [results](#results) below for its scan, the starts in the copies of the
  public build (the PoC) and the dev build with the deployed `rtxio.dll`'s hash, and Windows Defender.

## Results

- **The package** built from the branch, `0.0.0-dev.20261218185452+38a1784e` (2,459 files, 3,553,390,654 bytes):
  the new check read every native file and found none with a Windows 11-only import; the manifest lists
  `native/payload/runtime/rtxio.dll` at `5f9dfce5...4409` beside the merged `d3d9.dll` (`23a1f20e...b9eb`).
- **Windows Defender** (`tools/av_check.py --copy --wait 300`): the `.gma` and its 2,461 unpacked files clean.
- **The copy of the public build** (the PoC, build 27128702, loader 1.1.0): RTX active through `launcher_main`, the
  runtime's `d3d9.dll` and `rtxio.dll` loaded from the deployed package's folder, gm_construct loaded, the map
  lights' 137 lights, no Lua error, a normal quit, the copy put back clean.
- **The copy of the dev build** (27327625, refreshed by its daily task at 06:00 the same morning): the same.
- The publisher's test of its inputs found `tools/windows_imports.py` missing from `REPO_INPUTS`: added, so a
  change to the check is a change to the package.

## The upload

The push of `7f8bc117` built the package, and the upload stopped: "Couldn't initialize Steam!", then "Steam
preflight fallback refused: unreviewed gmpublish build". `tools/workshop.json` names the PoC's
`bin\win64\gmpublish.exe`, and since the PoC follows the public build (ADR 0422, the day before) that file is the
public build's (`380e983b...`), not the x86-64 build's the fallback was reviewed with (`fd999f4f...`, still in the
x86-64 copy with its `steam_api64.dll` `eb17909a...` and a `steam_appid.txt`). The fix went up from the same commit
with a copy of the config naming the x86-64 copy's `gmpublish.exe`: `0.0.0-dev.20261218194956+43c45afa`, digest
`687d599a...`, the package tested above; Steam's record of item 3829070317 says updated 2026-12-18 19:51:12 UTC,
3,553,390,654 bytes. For the hooks, an upload now takes this machine's `gmpublish` from the main checkout's
git-ignored `out\workshop\local.json`, which names the x86-64 copy's (`publish_workshop.py`, `test_publish_workshop.py`).

## Not tested

- No Windows 10 machine: the failure is shown from the import tables and Microsoft's documentation, and the fix by the
  same reading of the shipped files. RTX IO 7 is the library players on Windows 10 ran until 2026-12-17.
- Proton: Wine may not have the I/O ring functions either; not checked.

## Left

- A failed runtime load is invisible on the main menu (the panel shows no reason). Showing the start's reason there
  is a loader change, the user's decision.
- NVIDIA's RTX IO 0.6.39557084 does not load on Windows 10; a runtime built with it needs RTX IO 7 beside it, or RTX
  IO delay-loaded and gated on Windows 11, or a build without RTX IO.
