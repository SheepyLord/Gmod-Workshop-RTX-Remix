# Garry's Mod under Proton: GitHub issue 33 (2026-12-10)

**Follow-up, 2026-12-21:** the loader's fixes are in loader 1.1.0; the Model Hotloader's fix is in
[proton-hotloader-report.md](proton-hotloader-report.md), with a reply to GitHub issue 48.

GitHub issue 33 ("Proton Compatibility", opened 2026-12-07) asked for the loader and the RTX package to work in the
Windows build of Garry's Mod that Proton runs on Linux. The coordinating session gave it to this side session with the
user's request: "Proton can be used for our project to fit Linux and Steam Deck, please validate its compatibility.
1. The package should be compatible when ran by Proton on Linux. 2. The updated package should not have behaviour
changes in native windows. Check if this is possible, report honestly if not. Don't push to workshop or GitHub, work
and push to a branch instead."

Branch `proton-compat` from `origin/main` `b8320937`, worktree `out/worktrees/proton`. Nothing pushed, uploaded or
posted. [ADR 0379](../decisions/0379-garrys-mod-under-proton.md); the facts in
[RESEARCH.md](../RESEARCH.md#proton-and-wine-github-issue-33-2026-12-10-claude-adr-0379).

## Verdict

**It works on an NVIDIA GPU with the proprietary driver, with one launch option, once three fixes are released.**
Measured on a real Linux machine under Valve's Proton 11.0: the loader deploys and activates, the Remix runtime path
traces on the GPU, and the package's menu and modules run (see [What was tested](#what-was-tested)). Released loader
1.0.5 and the published package do **not** work under Proton today: the loader's deployment fails (the issue's
error), and with that fixed its activation and then the Model Hotloader at every map's start fail too. All three
are fixed on this branch, each only where the process runs under Wine, so Windows behaves exactly as before.

What a player needs, once a loader release and a package upload carry the fixes:

1. Force Proton 11 or newer for Garry's Mod (Properties, Compatibility; 11.0 was tested). Proton 10 lacks Windows'
   `icu.dll`, which the Model Hotloader's runtime imports; any Proton from 9 on enables NVAPI by default.
2. Put the release's two files in `bin\win64` as on Windows.
3. Launch options: `WINEDLLOVERRIDES="winmm,wsock32=n,b" %command%` (Wine otherwise loads its own `winmm.dll` and
   `wsock32.dll` and the loader never starts; `n,b`, not `n`).
4. An NVIDIA RTX GPU with the proprietary driver (595 tested).

What does not work or is not worth it:

- **DLSS frame generation** needs NVIDIA Reflex, which this driver does not offer to the runtime under Proton
  ("Not implemented in current driver installation"); the runtime then leaves frame generation off, and offers AMD's
  FSR frame generation instead. Public reports of other Remix games say DLSS frame generation hangs at the start under
  Proton where it is on; the runtime here never turned it on.
- **AMD GPUs (Mesa RADV)**: Remix games run since Mesa 23.x, slowly (public reports: an RX 7900-class card about
  16 fps in Portal with RTX); not tested here (no AMD GPU).
- **Steam Deck**: not practical. Public reports give Portal with RTX about 20-30 fps below 540p with fewer bounces;
  Valve rates every Remix game Unsupported on the Deck, and the loader's minimum profile asks for 8 GB of VRAM where the
  Deck has a 1-4 GB share of its 16 GB.

## What was wrong, and the fixes

### 1. Wine loads its own `winmm.dll` and `wsock32.dll` (a player step)

Wine prefers the DLLs it builds itself, whatever lies beside the game. Traced with `+loaddll` on the real public-branch
`gmod_win64.exe` and `launcher.dll`: with no override, `bin\win64\WSOCK32.dll` is Wine's builtin and nothing starts
(the reporter's "nothing is created in the native-loader directory"); with `wsock32` alone, the forwarder loads but the
`winmm.dll` it hands the start to is Wine's builtin again; with both, the loader starts. The loader cannot change this:
Wine decides before any of its code runs. Upstream Wine 11.6 and later load a DLL whose version resource is not
Microsoft's natively, which would need no override; no Proton has that yet.

### 2. The deployment could not list its own reserved folders (the issue's error, fixed in the loader)

A transaction reserves each new folder (the deployer's directory claims, `deploy.cpp` `reserve_dirs`), holds it open
with `DELETE` access for the rename that places it, and checks that it is still empty first. Windows' `FindFirstFileW` shares deletion; Wine's
(10, and Proton 10, 11 and Experimental) does not, so the listing fails with error 32 and the whole deployment is
undone. Under Wine only, `fs::visit` now reads such a folder through a handle of its own (`fs::visit_by_handle`). Loader
1.0.5 under Wine 10 gave the issue's line word for word; the branch deploys the 3.5 GB package in 40-42 s.

### 3. The command line could not be extended (fixed in the loader)

Activation appends the package's launch arguments (`-dxlevel 90 -nod3d9ex`, the window's size) to the process's
command line, in kernelbase's copies and the PEB. Windows' kernelbase keeps counted strings there; Wine's keeps two
plain pointers side by side, so the guarded swap, which checks a length before the pointer, refused (safely) and the
whole activation was rolled back. Under Wine only, the two kernelbase slots are swapped as pointers, nothing beside
them touched; the PEB's counted string as before.

### 4. The Model Hotloader ended the game at every map's start (fixed in the Hotloader's natives)

The Hotloader unpacks the model packages it ships (`MMDPACK2`, XPRESS Huffman blocks) at a map's start with Windows'
Compression API (`cabinet.dll`'s `CreateDecompressor`), which Wine does not have: Proton aborted the game with
`unimplemented function Cabinet.dll.40` (exit code `0x80000100`). Under Wine only, its codec stays closed: compressed
blocks are read with the portable XPRESS Huffman decoder its Linux build already had, and new blocks are stored raw, a
form every release reads. The decoder now also builds and is tested on Windows, block by block against Windows' own
`Decompress`.

### What else differs under Wine, and is left as it is

The ADR lists them: folder pins and handle-bound renames that NTFS enforces and Linux does not, links Wine 10 does not
show as links, the game claim's owner query, a coarse clock against file times, the processor set and Windows Error
Reporting having no effect, private bytes reported as 0. None of them stopped a start; each needs another program
working in the game's folder during a start, or only affects a diagnostic.

## What was tested

### Under Wine 10.0 (Ubuntu's build, rootless on the Linux test machine)

- **A file-API probe** (`out/proton/probe/wine_probe.cpp`, scratch), run on Windows and under Wine: the sharing
  difference, the handle reader, identities, volumes, renames, deletes, links, case, processes, processor sets.
- **The loader's own suite** (`nl_tests.exe "--skip=deploy faults:"`, copied over): 280 of 364 passed before, 355 of
  370 after; the 15 left are the Wine limits above (8 of them only because Wine 10 cannot make the junctions the tests
  build). The command-line round trip (`nl_cmdline_host`) passes under Wine and on Windows.
- **The real start-up chain**: the public branch's binaries (build 25375506) in a Proton-shaped layout (`S:` holding
  the library, a Workshop record naming the RTX item as subscribed) and the real package
  (`0.0.0-dev.20261209041908+369e666c`): the override matrix above; released 1.0.5 failing with the issue's error;
  the branch deploying and activating (runtime loaded, launch arguments added, engine patches and signed render
  recipes applied). No Steam client there, so the game stopped at its Steam check.

### Under Proton 11.0 through Steam (the same machine)

Steam for Linux, signed in by the user on a second account; Garry's Mod's public branch (Steam updated the copied
build 25375506 to 27128702) forced to Proton 11.0, the Steam Linux Runtime 4, the branch's two loader files, the launch
options `WINEDLLOVERRIDES="winmm,wsock32=n,b" PROTON_LOG=1 %command%`, the RTX package as the only subscription.

- The loader: `wine.version=11.0`, deployed, `activation.outcome=active`, the right GPU and memory profile.
- The runtime: the RTX 4090 Laptop GPU picked, ray tracing on, a 3840x2400 swap chain; Reflex unavailable, frame
  generation off, FSR frame generation available.
- The main menu with the package's menu UI and its diagnostics panel (`out/proton/shots/gmod-proton-1.png`).
- `gm_construct`: with the published Hotloader, the abort above; with the branch's Hotloader natives (swapped into the
  deployed add-on after the loader's start, with their hash records), the map loaded and path traced: the Enhanced
  sky's clouds, path-traced light and shadows, the PBR gravity gun (`out/proton/shots/construct-proton.png`). The
  runtime's log after the load: the Neural Radiance Cache did not initialise ("Could not check GPU device
  capabilities"), so the runtime used its other indirect lighting; no other error but the shader-model lines Windows
  has too.
- The rebuilt runtime also unpacks all 21 shipped model packages under Proton 11's Wine through the portable decoder
  (`mmdhl_xpress_tests`, run in the game's prefix).
- After the crash, the next start waited on the runtime's "RTX Remix Crash Report" prompt, answered No as
  `tools/poc_session.py` answers it. `quit` did not end the game within 60 s; the prefix's wineserver ended it (not
  looked into).

### On Windows

- `tools\test.ps1 -Config Release` on the branch: all checks passed (conventions, 2,753 Python tests with 15 skipped, the Release build, 64 of 64 CTest suites). The first run failed one test on the new ADR index row's missing status column, fixed.
- The new tests show the Windows path untouched: `wine:` tests (`test_wine.cpp`: no Wine branch taken on Windows,
  `fs::handle_listings()` stays 0, the same error text and code), the command-line tests (`test_cmdline.cpp` and the
  real kernelbase round trip in `nl_cmdline_host`), the Hotloader's `windows_packed_models` test.

### Not tested

- An AMD GPU, the Steam Deck, Proton 10 or Experimental, other Linux distributions, a Flatpak or Snap Steam.
- DLSS Ray Reconstruction (its support query fails: `NVSDK_NGX_Result_FAIL_UnsupportedParameter`). DLSS Super
  Resolution runs: see [Performance under Proton](#performance-under-proton-the-users-question-of-2026-12-10).
- Performance with the game covering a 2560x1600 screen (GNOME at 100 % or 200 %), Proton's Wayland driver
  (`PROTON_ENABLE_WAYLAND`), other desktops, and the same laptop on Windows.
- VR (SteamVR on Linux with Proton), multiplayer, the self-update, the Model Hotloader's imports and the worker process.
- The loader's x86-64-branch route (`winmm.dll` at `bin\win64\gmod.exe`'s entry point) under Wine; only the default
  branch's launcher route was run.

## Performance under Proton (the user's question of 2026-12-10)

The user asked whether the game is at least playable under Proton, and noted that players can turn upscaling and frame
generation on. Measured on the same machine: an RTX 4090 Laptop GPU (175 W limit; it ran at 136-152 W, 1590-2355 MHz,
84-89 C), an i9-13980HX (8 performance and 16 efficiency cores), NVIDIA 595.112.07, kernel 7.0, GNOME 50.1 on a
2560x1600 panel at 133 % scaling, Proton 11.0-3, the branch's loader and Hotloader natives, and the package's defaults
for that machine (performance tier medium: DLSS at Performance, frame generation off). Each run: a launch through
Steam, `gm_construct` loaded from the console, 100 s to settle, then the package's `rtx_agent_frames 30` (the game's
frame times from `RealFrameTime()`; a hitch is over twice the running median and 25 ms) beside `nvidia-smi` every
second, and a capture whose runtime overlay gives the frames shown on screen. Options came from a file the launch
options named in `DXVK_RTX_CONFIG_FILE`; nothing in the package was changed. Scripts: `out/proton/perf_run.sh`,
`perf_series.sh`.

| Output | Frame generation | Frames drawn (fps; median, p99 ms) | Shown on screen | GPU |
|---|---|---|---|---|
| 3840x2400 (what GNOME gives X11 at 133 %) | off | 42.2 and 41.3 (23.7-24.2; 25.3-25.4) | 43 | 100 %, 4.5 GiB |
| 3840x2400 | FSR 3 | 35.7 (28.1; 29.5) | 70 (65-77) | 100 %, 5.2 GiB |
| 2560x1600 (the panel's) | off, vsync off | 81.7 (12.2; 13.9) | 82 | 100 %, 3.4 GiB |
| 2560x1600 | off, the game's vsync | 57.9, 57.9, 58.0 (17.3; 18.5-18.9) | 58 | 58-61 % |
| 2560x1600 | FSR 3, the game's vsync | 59.3 (16.9; 18.7) | 115 (103-123) | 100 % |

- **Playable: yes.** With the package's defaults the GPU draws 42 fps at the 3840x2400 GNOME hands the game and 82 at
  the panel's own 2560x1600; FSR 3 frame generation shows 70 and 115. Frame times are even: the 99th percentile stays
  within 2 ms of the median, and no run had a hitch but the one below.
- **The GPU sets the pace, not Proton.** The GPU was at 100 % in every run the vsync did not cap, while the game's
  busiest threads each used about a third of a core. Holding every thread of the game to the performance cores
  (`taskset`, CPUs 0-15) changed nothing (58.0 fps against 57.9). How the same laptop does on Windows was not measured.
- **GNOME's fractional scaling costs half the frames.** At 133 %, GNOME gives X11 programs, which Wine's default driver
  is, a screen of twice the logical size (3840x2400) and shrinks the result to the panel, so the game draws 2.25 times
  the panel's pixels: the loader sizes the window from what the game sees (`-w 3840 -h 2400`). At 100 % or 200 %
  scaling X11 sees 2560x1600. The loader cannot tell the panel's size from inside the game.
- **58 fps with vsync at 2560x1600 is the test window, not the GPU.** A 2560x1600 window on the 3840x2400 X screen
  cannot be flipped, and Xwayland paces its presents with its own timer near 60 Hz: three launches gave 57.9-58.0 fps
  with the GPU at 58-61 %, and the runtime's vsync off (`rtx.enableVsync = 0`) gave 81.7 with the GPU at 100 %. A
  player at 100 % or 200 % scaling gets a window that covers the screen; that was not measured.
- **DLSS Super Resolution runs.** The runtime's internal resolution is half the output (`[NUMOS] [Cloud render]
  extent=1920x1200` at 3840x2400, `1280x800` at 2560x1600), and no run logged `DLSS context creation failed.
  Switching to TAA-U.` The startup state line's DLSS field reads 0 under Proton because it is written before NGX has
  finished starting (NGX's DLSS-NR warning comes 0.4-0.6 s after it).
- **Frame generation is FSR 3's.** DLSS frame generation and Reflex stay unavailable (above). FSR 3 doubles the frames
  on screen at a cost of 4-5 ms a drawn frame at 3840x2400. By its logic the package's start-up hint already names
  FSR 3 under Proton (it reads the runtime's live state: DLSS-G unsupported, FSR frame generation supported); the
  hint was not looked at on screen in these runs.
- **Proton turns the runtime's log off.** Without `PROTON_LOG`, Proton sets `DXVK_LOG_LEVEL=none`, which the runtime
  obeys: no `rtx-remix/logs/remix-dxvk.log` is written. `DXVK_LOG_LEVEL=info` in the launch options brings it back
  (used from the second run on).
- **One outlier.** The first launch after Steam restarted drew 22.1 fps with 97 hitches while `nvidia-smi` showed
  12.2 GiB in use and the overlay one core at 100 %; the repeat drew 41.3 fps at 4.5 GiB without a hitch. Not
  explained, not seen again.
- **Before the series**, another program on that machine held 14.6 of the GPU's 16 GiB: the game got 1.2 GiB and drew
  10 fps. The user had it stopped (and left off) for these runs.

## For the release

- Loader changes (`loader/core`, `loader/proxy`) need the user's approval and a loader release; the release notes and
  `dist/README-native-loader.txt` should carry the launch options.
- The Hotloader change needs its four natives and their two hash records in `packages/model-hotloader`, then a package
  upload; until then a Proton player's game still ends at a map's start. Done on this branch: the four natives built here with `tools\ci\build_hotloader.ps1` (release 2.3.1, build
  `295c54957050-20261210T093913Z`) and their two records imported with the changed sources, `source/Source.md` and
  `source/proton-compression.patch`; `inputs.py verify` passes. A release builds them again on GitHub (ADR 0108).

## The machines

- The Linux test machine is the user's, given for this test and described by them as disposable. Installed there:
  Wine 10.0 extracted from Ubuntu's archive (no root), then with the user's passwordless sudo: i386 packages, Ubuntu's
  `steam-installer` (the Steam license accepted for the user, at their choice), `vulkan-tools`, `x11-apps`,
  `imagemagick`, `xdotool`. Garry's Mod's EULA (Facepunch's Terms of Service of 2 December 2026) was accepted for the
  user's second account, at their word. That account's 821 subscriptions began to download when the game was installed;
  the user removed them, the RTX item was subscribed again (only it), and the 111 items already downloaded were
  deleted from that machine. Steam Cloud: the game's `cfg/config.cfg` in Steam's remote storage was made read-only on
  that machine before the first run, so a test run could not change the copy the user's other computers get.
- Scratch, all git-ignored: `out/proton/` (probes, the helper `helper/nl_proton_helper.cpp` that sends a console
  command or subscribes through Steam's API inside the game's prefix, screenshots, the run driver), `out/hl-proton/`
  (the Hotloader stage and build).

## Draft reply to issue 33 (for the user to post)

> Thanks for the detailed report. It made the problem easy to reproduce: we ran it on a Linux machine with an NVIDIA
> GPU under Wine 10 and Proton 11.
>
> Two separate things were happening:
>
> 1. **Nothing in `native-loader` without overrides.** Wine and Proton prefer their own `winmm.dll` and `wsock32.dll`
>    over the ones in `bin\win64`, so the loader never starts. Overriding both, as you did, is the right fix. In Steam,
>    set Garry's Mod's launch options to:
>
>    ```
>    WINEDLLOVERRIDES="winmm,wsock32=n,b" %command%
>    ```
>
>    (`n,b`, not just `n`.)
> 2. **`cannot list ... dir-claims/0 (Windows error 32)`.** This is a bug on our side that only shows up under Wine:
>    Wine lists folders slightly differently from Windows, and the deployment step tripped over it. Once that was
>    fixed, two more Wine-only problems turned up behind it: the loader couldn't add its launch arguments, and the
>    Model Hotloader crashed the game when a map loaded (it used a Windows compression API that Wine doesn't have).
>    All three are fixed and waiting for the next loader release and package update. None of the fixes changes
>    anything on Windows.
>
> With the fixes, under Proton 11 and the launch options above, the loader deploys and activates, and the game path
> traces on an RTX GPU with NVIDIA's proprietary driver. Limits:
>
> - DLSS frame generation isn't available under Proton: NVIDIA Reflex isn't, and frame generation needs it.
> - AMD GPUs may run it slowly through Mesa's RADV. We haven't tested that.
> - The Steam Deck isn't a realistic target for path tracing.
>
> Performance is close to what the GPU gives on its own: on an RTX 4090 Laptop GPU, `gm_construct` with the default
> settings (DLSS) ran at about 82 fps at 2560x1600 and 42 fps at 3840x2400, with even frame times. FSR 3 frame
> generation (RTX Remix > Remix settings, or Alt+X) roughly doubles the frames on screen. If your desktop uses
> fractional scaling (GNOME at 125-175 %), Windows games get a larger screen than your panel and the game draws all
> of it; 100 % or 200 % while you play avoids that. For a bug report, add `DXVK_LOG_LEVEL=info` to the launch
> options: Proton turns RTX Remix's log off otherwise.
>
> We'll post here when the release is out. If you try it before then and something else breaks, the main menu's
> **Copy diagnostics** and `native-loader\logs\loader.log` are the most useful things to attach. Under Proton, the log
> now records the Wine version as well.
