# 0379: Garry's Mod under Proton: Wine-only paths in the loader and the Model Hotloader, and two overrides for players

- Status: Proposed 2026-12-10, on the branch `proton-compat`. GitHub issue 33 ("Proton Compatibility"), given to a
  side session with the user's request: "Proton can be used for our project to fit Linux and Steam Deck, please
  validate its compatibility. 1. The package should be compatible when ran by Proton on Linux. 2. The updated package
  should not have behaviour changes in native windows. Check if this is possible, report honestly if not." A loader
  change, so it waits for the user's approval and a loader release; nothing here is in a release.
  Since then: the loader's part was released in loader 1.1.0 on 2026-12-13, at the user's word. The Model Hotloader's part
  (decision 4) goes into the RTX package after the user's "Review and merge all items" of 2026-12-21
  ([proton-hotloader-report.md](../handover/proton-hotloader-report.md)).
- Report: [proton-report.md](../handover/proton-report.md). Facts: [RESEARCH.md](../RESEARCH.md#proton-and-wine-github-issue-33-2026-12-10-claude-adr-0379).

## Context

Garry's Mod's Windows build runs on Linux and the Steam Deck through Proton, Valve's build of Wine. The issue's
reporter put the loader's two files in `bin\win64`, and nothing happened. They then set `winmm` and `wsock32` to
native in `winecfg`: the loader started, and its deployment stopped with
`cannot list S:\steamapps\common\GarrysMod\native-loader/staging/1/dir-claims/0 (Windows error 32); the change was undone`.

Both observations come from Wine, and both were reproduced here, first with the real public-branch `gmod_win64.exe`
and `launcher.dll` under Wine 10.0 on Linux (a Proton-shaped `S:` drive holding the library, the real RTX package),
then in Steam under Proton 11.0. Behind them were two more:

1. **Wine prefers its own `winmm.dll` and `wsock32.dll`.** With no override, Wine's load order for a DLL it builds
   itself is builtin first, wherever the game's copy lies (`LO_DEFAULT` in Wine's and Proton 10 and 11's
   `dlls/ntdll/unix/loadorder.c`). Traced: `bin\win64\WSOCK32.dll ... builtin`, and no `loader.log`. With `wsock32`
   alone set to native, the forwarder loads and hands the start to `bin\win64\winmm.dll`, which Wine again answers
   with its builtin, so nothing starts. Only with both set to native does the loader run. Upstream Wine 11.6 and later
   prefer a DLL whose version resource is not Microsoft's, which would load ours without an override; no Proton has
   that heuristic yet.
2. **Wine's `FindFirstFileW` does not share deletion.** Wine 10 and Proton 10, 11 and Experimental open the folder to
   list with `FILE_SHARE_READ | FILE_SHARE_WRITE`; Windows shares deletion as well (upstream Wine added it in 11.17).
   A deployment reserves each new folder of a transaction (the deployer's directory claims, `deploy.cpp` `reserve_dirs`), holds it open with `DELETE`
   access for its later rename, and checks that it is still empty before the rename: on Windows that listing works;
   under Wine it is a sharing violation, error 32, and the whole transaction is undone. Released 1.0.5 gave the
   issue's line, word for word, in the reproduction.
3. **kernelbase's command line is two plain pointers under Wine.** Activation appends the package's launch arguments
   to the command line through kernelbase's copies and the PEB, after checking each record's length and capacity.
   Wine keeps `GetCommandLineW` and `GetCommandLineA` as plain pointers side by side; the check read the neighbouring
   bytes as lengths and refused, and the activation was rolled back.
4. **Wine has no Compression API.** Under Proton 11 the game ended at the first map with
   `unimplemented function Cabinet.dll.40` (`CreateDecompressor`): the Model Hotloader unpacks the model packages it
   ships, XPRESS Huffman blocks Windows' `Compress` wrote, when a map starts.

Under Wine every other step of the start-up ran: the forwarder's route to `LauncherMain`, the account and
subscription checks (Proton has no `ActiveUser`, so the account policy falls back to the item's `subscribedby` as
ADR 0313 intends), the signed render recipes, and the runtime's files. With the four answers below, `gm_construct`
path traced under Proton 11 on an RTX 4090 Laptop GPU.

## Decision

1. **The loader knows Wine by ntdll's `wine_get_version` export** (`nl::wine`, `loader/core/src/wine.cpp`). Windows'
   ntdll has no such export. Every behaviour of the loader that differs under Wine asks `wine::active()`, so on
   Windows none of it runs; tests show that on Windows the new code is never reached.
2. **Under Wine, a folder `FindFirstFileW` cannot list for a sharing violation is read through a handle of its
   own** (`fs::visit_by_handle`: `FILE_LIST_DIRECTORY`, sharing reading, writing and deletion, entries from
   `GetFileInformationByHandleEx(FileIdBothDirectoryInfo)`). Same entries, same error text and code when it cannot.
   On Windows a sharing violation fails as it always has. With a Wine that shares deletion (upstream 11.17 and later)
   the fallback simply never runs.
3. **Under Wine, the command line is extended through kernelbase's pointers.** The two kernelbase slots are swapped as
   plain pointers, nothing beside them read or written; the PEB's counted string is swapped and checked as before.
   On Windows the records are counted strings, as always.
4. **Under Wine, the Model Hotloader never opens the Compression API.** It reads compressed blocks with the portable
   XPRESS Huffman decoder its non-Windows build already had, and stores new blocks raw, a form every release reads
   (`source/proton-compression.patch`). Its test now also runs on Windows, where the portable decoder must give each
   shipped block exactly as Windows' `Decompress` does.
5. **`loader.log` names the Wine** that runs the game (`wine.version=`, `wine.build=`), under Wine only, so a Proton
   report carries it.
6. **Players set the two overrides.** Wine chooses which `winmm.dll` and `wsock32.dll` to load before any of the
   loader's code runs, so the loader cannot do it for them. In Steam, Garry's Mod's launch options:
   `WINEDLLOVERRIDES="winmm,wsock32=n,b" %command%`. `n,b` and not `n`: each proxy loads the system's own DLL of its
   name, which under Wine is a builtin. Proton's own overrides (DXVK's `d3d9=n`) are appended after the player's and
   still apply.

## What stays different under Wine, and is left as it is

Found by running the loader's tests under Wine 10.0 (355 of 370 pass with this change; 280 of 364 passed before):

- **Folder pins are advisory.** Linux lets a folder with open files be renamed, so the parent handles that keep a
  deployment's folders in place on Windows do not stop another program. Nothing renames those folders while the game
  starts; a renamed folder makes a deployment fail and be undone.
- **A delete or rename through a handle follows the name, not the file.** If another program swaps a file in the
  instant between the loader's check and its change, Wine acts on the newcomer. The same race needs a program writing
  the game's folders during its start.
- **Links.** Wine 10 cannot make a junction and does not report Unix symbolic links as reparse points, so the loader's
  refusal of links below the game folder does not see them (Wine 10.19 and Proton 11 add reparse points). On Linux,
  the game folder belongs to the player, whose programs can already write anywhere the game can.
- **The game claim** (ADR 0315) needs `NtQueryMutant`'s owner information, which Wine lacks: a claim cannot be read,
  and the deployer's running-game check falls back to the executable image, as loader 0.16.0 decided.
- **Session evidence** (ADR 0063): Wine reads `CLOCK_REALTIME_COARSE`, up to a tick behind the times Linux gives new
  files, so a file written in the last 2 ms before the exit observer looks written after it. The tests that write and
  read in the same instant fail; an exit report, written seconds later, is unaffected.
- **The processor set** (ADR 0316) has no effect: Wine's `SetProcessDefaultCpuSets` is a stub. **Windows Error
  Reporting's** snapshots do not exist under Wine; the loader logs "process flags unreadable" and goes on.
- **Memory telemetry**: Wine reports a process's private bytes as 0.
- **The Remix runtime under Proton** (not the loader's to change): NVIDIA Reflex is not offered to it on the tested
  driver, so DLSS frame generation stays off (FSR frame generation is offered); the Neural Radiance Cache does not
  initialise ("Could not check GPU device capabilities"), and the runtime uses its other indirect lighting. Proton 10
  and older lack Windows' `icu.dll`, which the Hotloader's runtime imports: use Proton 11 or later.

## Alternatives not taken

- **Change the deployer's claim order** (list the reserved folder before holding it open). It would change Windows'
  behaviour and reopen the race the directory claims close; the fallback keeps Windows exactly as it is.
- **Always list through a handle.** One code path for both, but a change on Windows for a Wine bug Wine has since
  fixed upstream.
- **Write the overrides into the Wine prefix's registry** from the loader. The loader only runs once the overrides
  are already in place.
- **A Linux build of the loader.** The game Proton runs is the Windows game; a native Linux Garry's Mod has no
  Direct3D 9 and no Remix.

## Consequences

- On Windows nothing changes: `wine::active()` is false, the new listing is never called (counted by
  `fs::handle_listings()` in `test_wine.cpp`), the command line is swapped as counted strings (`nl_cmdline_host`), the
  Hotloader opens the Compression API as before, and every existing test passes unchanged.
- Under Proton 11 with the two overrides, the loader deploys and activates, and `gm_construct` path traces with the
  Hotloader's change in place (the report). The limits are the runtime's and the hardware's: an NVIDIA GPU with the
  proprietary driver; no DLSS frame generation; AMD and the Steam Deck outside it.
- The player README (`dist/README-native-loader.txt`, "Linux (Proton)") carries the launch options for the next loader
  release, whose release notes should too; until then the reply to issue 33 does.
