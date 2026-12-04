# The minimum specification and GMod's warnings under RTX (2026-11-29)

The user's two requests of 2026-11-29, as they wrote them:

> 1. The problem section shows 8 Hardware and configuration warnings, when RTX remix is on they can be dismissed
>    (hidden or add a note telling user that they does not matter).
> 2. Add another tab in the main menu, if user's spec does not match our minimum spec, display a dismissible warning
>    and tell user that their hardware is not supported and is expected to break.

The minimum specification, as the user gave it: Windows 11, 64-bit; Intel Core i5-10600K / AMD Ryzen 5 5600X; at
least 16 GB of installed RAM; at least 8 GB of video memory: NVIDIA GeForce RTX 3060 8 GB Laptop GPU / AMD Radeon RX
6700 XT 12 GB.

Done by Claude as a side session, on the branch `menu-spec-notice` (worktree `out\worktrees\spec`, from `origin/main`
at `cf05275d`). **Nothing committed, pushed, merged or published.** Package only: the companion's new menu script
`nativeloader/menu/requirements.lua` and its translations, the in-game guide's "What your computer needs", the render
guard's list of the package's Lua; the RTX client module's menu API (`loader/client`: `system_facts.cpp`, `module.cpp`;
`gmsv_nlrtxclient_win64.dll`, which ships in the fixes part, rebuilt and imported); README.md's requirements. No loader
(`winmm.dll`) change. Decision: [ADR 0335](../decisions/0335-the-minimum-specification-and-gmods-warnings-under-rtx.md);
facts with file and line references: [RESEARCH.md](../RESEARCH.md) "GMod's Problems window under RTX, and the facts
for a minimum specification".

## The question and the user's answer

"Another tab in the main menu" could mean a new tab in GMod's Problems window (the window in the user's screenshot,
beside Lua Errors, Problems and Permissions) or a card in the main menu. Asked with three options (the tab and a card at
start, recommended; the card only; the tab only, its warning counted on the warning sign), the user answered **"Tab
only"**: the warning sits in the new tab with a Dismiss button and counts on the main menu's warning sign; no card at
start; the eight GMod warnings stay hidden. The first build had the recommended tab and card; it was reworked to the
answer before the final checks.

## What changes for the player

- **GMod's eight warnings** in RTX starts (four hardware: Pixel Shaders 1.4 and 2.0, Vertex Shaders 2.0, HDR; four
  configuration: the DirectX level 80, specular reflections off, bump mapping off, multicore rendering on) are left out
  of the Problems window and of the main menu's warning sign. RTX Remix causes all eight on purpose: its runtime gives
  Source no shaders and the RTX session sets those cvars. The Quick fix of two of them (`mat_specular 1`,
  `mat_bumpmap 1`) would have undone RTX settings. Every other warning shows as before.
- **The RTX Remix tab** in the Problems window (after GMod's three) shows each part of the computer against the minimum
  (meets / below / could not be checked, what it has, the minimum). It also says why the eight warnings are left out and
  lists the ones left out in this start, in GMod's own words.
- **Below the minimum**, the tab warns: "This computer is below the minimum specification for RTX Remix", that the
  hardware is not supported and RTX Remix is expected to break (crashes, missing images or very low frame rates), with
  **Dismiss**. Until dismissed, the warning counts one on the main menu's warning sign (GMod's yellow), the tab has the
  error icon, and the warning sign opens the window on this tab (GMod's Lua errors still come first). Dismissed, the tab
  says so and offers **Show the warning again**; a computer that later falls short in another way is warned again.
- In the companion's six languages (zh-CN, zh-TW, ja, ko, fr, ru), scaled by `ScrH() / 1080` like the other panels.
- README's graphics row and the in-game guide's "What your computer needs" now state the same minimum: README named
  "AMD Radeon RX 6000 series or newer" (narrowed to the user's RX 6700 XT class), the guide "NVIDIA RTX 20 or newer,
  AMD Radeon RX 6000 or newer, or Intel Arc".

## The rules (ADR 0335 point 4)

| Part | Meets the minimum when |
|---|---|
| Operating system | Windows' real build is 22000 or later (Windows 11) |
| Processor | At least 6 physical cores, and AMD CPUID family 25 (Zen 3, the 5600X's) or later, or an Intel Core of the 10th generation or later by its brand string (Core Ultra and Core 3/5/7 count as later) |
| Memory | At least 15 GiB installed (16 GB modules read exactly 16 GiB); without the installed total, 13.5 GiB usable |
| Graphics card | Some adapter with at least 7 GiB of dedicated memory (an 8 GB card reads about 7.8 GiB) and a model of the class: GeForce RTX 3060 and up in the 30 series, any GeForce RTX of the 40 series on, professional RTX by memory; Radeon RX 6700 and up, RX 7600 and up, RX 9060 and up, Radeon PRO W alike |

A part that cannot be checked (an Intel Xeon, an unknown vendor, a later Radeon numbering, an older client module's
missing facts) never warns. Known consequence of the generation rule: some older 8-core chips (an i9-9900K, a Zen 2
Threadripper) are "below" although about as fast; the warning can be dismissed for good. Integrated graphics and Intel
graphics are below (not in the specification).

## How it works

The RTX client module runs the companion's menu scripts once in the menu realm of a verified RTX start (R24), so the
script never runs without RTX. GMod's menu files are Steam's and stay untouched; the script wraps in memory:

- `FireProblem` and `ClearProblem` (globals of `problems.lua`): the eight ids are not added, the ones raised before the
  script ran are cleared (GMod recounts the warning sign);
- the `Init` of the `ProblemsPanel` control table, which `vgui.Create` merges into every window it opens: the tab is
  added after GMod's three;
- the main menu panel's `SetProblemCount` (GMod sends its count there): one more while the warning is on; the script
  sends GMod's count again, rebuilt from the globals `ErrorLog` and `Problems`, when the warning changes;
- the global `OpenProblemsPanel` (the warning sign's click): on the RTX Remix tab while the warning is on, unless there
  are Lua errors.

A five-second timer wraps them again after a menu reload. The facts come from a new menu API function of the RTX client
module, `system()` (menu realm only, no argument): Windows' version (`RtlGetVersion`), the processor (CPUID brand
string, vendor, family, model; physical cores from `GetLogicalProcessorInformationEx`; threads), the installed
(`GetPhysicallyInstalledSystemMemory`) and usable memory, and each hardware adapter (DXGI through the loader core's
`graphics_adapters`). An older module lacks it: the script then checks only what the loader's `status.json` has.

Console commands: `nativeloader_requirements` (facts, verdicts, the warning's state), `nativeloader_requirements_reset`
(counted again after Dismiss), `nativeloader_requirements_open [problems]`, `nativeloader_requirements_preview
[dismiss|off]` (a sample computer below the minimum, counted and shown; keeps nothing). Details:
[requirements.lua.md](../../companion/nativeloader/lua/nativeloader/menu/requirements.lua.md).

## Evidence

- **C++:** `tools\build.ps1 -Config Release`; `nl_client_catalog_tests` 64/64, the new `test_system_facts.cpp` 5/5.
  `tools\ci\repo_builds.py refresh` built and imported `fixes/modules/gmsv_nlrtxclient_win64.dll` (SHA-256
  `559669fa...`; a new Git LFS object of 271,764 bytes); its `files.json` provenance names `<repo>`;
  `tools\inputs.py verify`: 16 parts, 0 problems.
- **LuaJIT:** `test_requirements_notice.py` 13/13 (9 harness scenarios). Mutations of the warning sign's +1, of the
  window's switch to the tab and of Dismiss's recount each fail the `below` scenario. **Translations:**
  `companion_i18n.py check` passes, 1002 strings in each language.
- **PoC** (`tools\qa\disk_space_session.py --command ...`, which holds the PoC lock, preserves and restores the PoC,
  runs `poc_session.py --addons --workshop --menu-shot --menu-console`), with packages built from this branch. The
  package build in the worktree fails on the `hl2-pbr-rtx` part (a 260-character path, see RESEARCH), so the PoC
  packages were built from a copy of `tools/workshop.json` without that part; nothing of the change is in it.
  - **Run 1** (`out\spec-poc\run1-en`, the first build with the card, English, 1920x1080; normal quit, "menu scripts
    8"): the module's facts ("Windows 10.0 build 26300; AMD Ryzen 9 9950X3D 16-Core Processor (AuthenticAMD, family 26,
    model 68, 16 cores, 32 threads); memory 65536 MiB installed, 63147 MiB usable; NVIDIA GeForce RTX 5090 (vendor
    0x10DE, 32187 MiB); AMD Radeon(TM) Graphics (vendor 0x1002, 2021 MiB); verdict ok"), all eight warnings left out.
    `menu.png`: the warning sign shows 2 (two Workshop add-on conflicts of the PoC's subscriptions) where the user's
    screenshot had the eight. `menu-2.png`: GMod's Problems tab with only its Addons group, the fourth tab RTX Remix.
    `menu-3.png`: the RTX Remix tab, all four parts green, the eight left out in GMod's words. (Its card screenshots
    belong to the design the user did not choose.)
  - **Run 4** (`out\spec-poc\run4-en`, the tab-only build, English, developer console hidden; normal quit, "menu
    scripts 8"): `menu-2.png` (`open problems`, as the warning sign opens it): GMod's Problems tab with only its Addons
    group. `menu-3.png`: the RTX Remix tab for this computer, all four parts green. `preview`, `menu-4.png`: the warning
    sign at 3 in GMod's severity-1 yellow (255, 200, 0). `open problems`, `menu-5.png`: the window on the RTX Remix tab
    with the four parts red, "This computer is below the minimum specification for RTX Remix", the sentence that the
    hardware is not supported and RTX Remix is expected to break, and **Dismiss**. `preview dismiss`, `menu-6.png`: "You
    dismissed this warning: the main menu's warning sign no longer counts it." and **Show the warning again**, the
    monitor icon.
  - **Run 5** (`out\spec-poc\run5-ja`, the tab-only build, Japanese through the companion's saved language, developer
    console hidden; normal quit, "menu scripts 8"): `menu-1.png`: the warning sign at 2, grey (the two add-on conflicts).
    `nativeloader_requirements_preview`, `menu-2.png`: the sign at 3, yellow (the sample counted at severity 1).
    `nativeloader_requirements_open problems` (as the sign opens it), `menu-3.png`: the window on the RTX Remix tab
    (error icon): 最低要件 with the four parts red (Windows 10, the i5-8400 with 6 cores, 8 GB, the GTX 1660 SUPER
    with 6 GB), the red box "このコンピューターは RTX Remix の最低要件を満たしていません" and its button 非表示にする;
    lines broken between characters inside the boxes. `preview dismiss`, `menu-4.png`: the grey note and
    警告を再表示する, the tab's monitor icon. `preview off`, `menu-5.png`: the sign back at 2. `nativeloader_requirements_open`,
    `menu-6.png`: this computer in Japanese, all four parts green, the eight left out in GMod's (English) words.
  - The crash folders in the PoC's `native-loader/logs/sessions` during these runs hold minidumps written on the
    previous day (20:03-20:13 UTC, by processes started then, read from their headers): each start collects older dumps
    under its own process id. Run 5's game (pid 39136) quit normally.
- **Gate:** `tools\test.ps1 -Config Release` with `NL_FIXES_CLONE` set, in `out\worktrees\spec` on the final tree: exit 0,
  repo conventions OK, CTest 35/35, Python 2,307 + 29 + 26 tests (one skip each), "All checks passed". It was held back
  while the perf round's queue (`out\perf1\queue2.log` in the main checkout) measured, and started when its fifth job
  ended; a sixth job (`vt-turnover-h4k`, 4K) started in the same second, so the gate (03:34:28-03:42:06 UTC) overlapped
  that job's first eight minutes.

## Seen in the PoC: a 2D frame drawn wrong

In run 1 the card preview, stacked on the Problems window with the developer console open, drew wrong: filled
rectangles missing (its background, buttons, the dimming) while text and textured corners drew, and the console's text
sheared diagonally. The same card code drew correctly alone in ADR 0260's PoC runs. The pattern points at the runtime's
handling of a large 2D frame. The card is gone in the chosen design; the tab drew correctly over the same console.

## Not done

- **`dist/README-native-loader.txt`** (the loader's release bundle guide) still has the older graphics line ("NVIDIA RTX
  20 or newer, AMD Radeon RX 6000 or newer, Intel Arc"); it ships with the next loader release, not the package.
- **nlctl's link check past MAX_PATH** (`loader/core/src/package.cpp:80`): a path longer than 259 characters is reported
  as "a link or reparse point" because `GetFileAttributesW` fails and its error value has the reparse bit. A loader-core
  change (it is also the loader's own reader of local folders), so left for the user's approval.
- A real computer below the minimum (the facts come from the module; the rules are the harness's), a 4K screen in the
  game (the harness checks the scaling; the PoC display is 1920x1080 logical), the field install.

## For the merge

All changes are uncommitted in the worktree. Merging them into `main` publishes the package (the fixes part's module
changed). Shared docs got additive edits: the top of CHANGELOG and ROADMAP, the end of RESEARCH and TESTING, the
decisions index row after 0279, the AGENTS.md status line and "latest is" chain, the client READMEs. The decision was
drafted as ADR 0280, the next free number on `origin/main` at `cf05275d`; on `main` that number went to performance
round 1, so the record is ADR 0335 (the last section).

## Brought onto main (2026-12-03)

The user, 2026-12-03, with a screenshot of GMod's Problems window in an RTX start listing the eight warnings: "We had
worked on this before, but currently the problems menu does not have a description saying the 8 issues are not a
problem (or hiding the 8 issues shown)." The work above was never committed or merged, so their game still listed
them. Claude (a subagent of the lead's session) brought it onto the branch `problems-tab`, from `origin/main` at
`f785f205`, in the worktree `out\worktrees\probtab`, as built: the design the user chose ("Tab only") is unchanged.
Committed on that branch only; not pushed, merged or published.

**What changed in the port.**

- The new files were copied as they were: `requirements.lua` and its `.md`, `system_facts.h` and `.cpp`,
  `test_system_facts.cpp`, `requirements_harness.lua`, `test_requirements_notice.py` and their `.md`, this report.
- The decision record is [ADR 0335](../decisions/0335-the-minimum-specification-and-gmods-warnings-under-rtx.md)
  (0280 went to performance round 1 on `main`; 0333 and 0334 are taken by other work of this round), accepted with the
  user's requests of 2026-11-29, their "Tab only" and their request of 2026-12-03, in the format of `main`'s current
  records. Every link to and mention of 0280 in these files names 0335.
- The changed files took the worktree's hunks by hand, on `main`'s current versions: `loader/client/module.cpp`
  (`MenuSystem` after `MenuDiskSpace` and its line among the menu helpers; the self-update calls `main`'s module gained
  with ADRs 0317 and 0323 are untouched), both CMake lists, the client READMEs, `_nativeloader_guard.lua` (its bundled
  list also has `branch_notice.lua` now; the new line keeps the name order), the guide's "What your computer needs"
  (unchanged on `main` since), README.md (its requirements now name the default branch's game and about 10.5 GB of
  disk; only the graphics row and the tab's line changed), CHANGELOG (a section of its own, dated 2026-12-03), a ROADMAP
  row (its table holds the newest items now), the decisions index (after 0332), the AGENTS.md status line and "latest
  is" chain, the handover index, RESEARCH and TESTING (sections at the end).
- Translations: `companion_i18n.py update`, then the 32 new texts' translations from the worktree's catalogs (the same
  English, its translation), every other entry as `main` has it: in each language 32 added, the guide's two old texts
  dropped, none changed. The update also renewed `branch_notice.lua`'s stale `#:` references in the six catalogs; the
  add-on catalogs' stale references (`cl_rtx_settings.lua`) were left as `main` has them. `check` passes with 1015 texts
  in each language.
- The RTX client module: `repo_builds.py refresh` built and imported `fixes/modules/gmsv_nlrtxclient_win64.dll`
  (854,016 bytes, SHA-256 `f99e2552...`, a new Git LFS object of 317,164 bytes); `files.json`'s provenance names
  `<repo>`; `inputs.py verify`: 17 parts, 0 problems.
- Since `main`'s nlctl reads long package paths ([ADR 0314](../decisions/0314-small-fixes-of-the-next-loader.md), item
  4), "nlctl's link check past MAX_PATH" under "Not done" above no longer applies: `tools\build_package.py` built the
  whole package, `hl2-pbr-rtx` included, from this worktree's 65-character root (2428 files, 3,507,779,373 bytes).

**GMod's menu on the public build.** The user's game is on GMod's public branch since 2026-12-03 (build 27124575,
`gmod_win64.exe`); the work above was tested on the PoC's x86-64 build of 2026-11-12. In a copy of build 27124575
(made that day from the user's game, outside the Steam library), `problems_pnl.lua`, `html/menu.html`,
`html/js/menu/control.Menu.js` and `scriptedpanels.lua` are byte for byte the PoC's, and `problems.lua` and `mainmenu.lua`
differ in one and two lines that the script does not touch; every global, control table, function and line the script
relies on is the same ([RESEARCH.md](../RESEARCH.md), "The public branch's build 27124575"). Nothing was adapted.

**Tests.**

- LuaJIT: `test_requirements_notice.py` 13/13. C++: `nl_client_catalog_tests` "system facts:" 4/4 and "client module:
  system" 1/1, on the hidden desktop.
- Gate: `tools\test.ps1 -Config Release` in the worktree with `NL_FIXES_CLONE` set, before the in-game check: repo
  conventions OK, CTest 63/63, Python 29 + 29 + 2,622 tests (1, 1 and 13 skipped), "All checks passed." Again after
  the in-game check, on the tree as committed but for this report's lines on the gate: the same counts, "All checks
  passed."

**In the copy of the public build 27124575** (the loader built in this worktree, `poc_session.py --root <copy>
install --allow-local` with the package built here; every run on the hidden desktop through
`tools\lib\hidden_desktop.py`, under the shared PoC lock; `run --addons --workshop --map gm_construct --width 1920
--height 1080 --menu-shot --menu-console ...`; English). Both runs quit normally (exit 0), path traced gm_construct,
and logged "menu scripts 9" (`main`'s eight and this one) and no Lua error.

- Run `en` (`out\probtab\ev\en`, the developer console open, as `poc_session.py` starts the game): the start line
  lists the module's facts (Windows 10.0 build 26300; AMD Ryzen 9 9950X3D, AuthenticAMD, family 26, model 68, 16
  cores, 32 threads; 65,536 MiB installed, 63,147 MiB usable; NVIDIA GeForce RTX 5090 with 32,187 MiB and the
  processor's Radeon graphics with 2,021 MiB), "verdict ok", "warning none" and, when the script ran, the four hardware
  problems left out; at the first command all eight were. `menu.png`: the warning sign at 2, grey (two Workshop add-on
  conflicts of the account's subscriptions), where the user's screenshot listed the eight. `menu-2.png`
  (`nativeloader_requirements_open problems`, as the warning sign opens it): GMod's Problems tab with only its Addons
  group, no Hardware or Configuration group, and the fourth tab RTX Remix. `menu-3.png` (`nativeloader_requirements_open`):
  the RTX Remix tab, all four parts "Meets the minimum" (Windows 11, build 26300; the processor with 16 cores; 64 GB
  installed; the RTX 5090 with 32 GB), "This computer meets the minimum specification.", and "GMod's warnings while RTX
  Remix is on" with the reason and the eight in GMod's words. `menu-4.png` (`nativeloader_requirements_preview`): the
  sign at 3 in GMod's yellow (255, 200, 0). `menu-5.png` (`open problems`): the window on the RTX Remix tab (its icon
  the warning's), the four parts red, the red box with "This computer is below the minimum specification for RTX
  Remix", the sentence that the hardware is not supported and is expected to break, and **Dismiss**. `menu-6.png`
  (`preview dismiss`): the note "You dismissed this warning: the main menu's warning sign no longer counts it." and
  **Show the warning again**. `menu-8.png` (`preview off`, then `open problems`): GMod's Problems tab again.
- With the console open, `menu-5.png` and `menu-6.png` show the 2D fault seen in the PoC's run 1: the button's filled
  rectangles not drawn (its textured corners and its text were) and lines of the console's text drawn sheared across
  the top of the screen. Run `en-noconsole` (`out\probtab\ev\en-noconsole`, the same commands after `hideconsole`;
  numbered one higher) drew everything: `menu-3.png` GMod's Problems tab, `menu-4.png` the RTX Remix tab, `menu-5.png`
  the sign at 3 in yellow, `menu-6.png` the warning with its **Dismiss** button whole, `menu-7.png` the dismissed note
  with **Show the warning again** whole, `menu-9.png` GMod's Problems tab. A player sees the window with the console
  closed; the fault lies in how the runtime draws a large 2D frame, not in the tab.
- Afterwards `poc_session.py uninstall` (the copy checked against the depot manifests 4001_2224458212781349706 and
  4002_6257979870140140188: 2901 files as Steam has them, 0 missing or changed), then the copy's other files put back
  from a snapshot taken before the install: 62 files and 17 folders the runs made deleted (the Model Hotloader's two
  Workshop models among them), 36 files restored (settings, databases, the earlier loader's leftover logs, Remix's
  caches and logs, the data folder's files, the earlier `console.log`). Twelve files the game itself rewrites at each
  start or quit (`chromium.log`, `metrics.txt`, `nrc_session_log.txt`, `steam_appid.txt`, `GameState.txt`,
  `voice_ban.dt`, `cache/demoheader.tmp`, `settings/mapkeys.res`, the spray, `platform/config`'s two files) keep these
  runs' contents. `verify_install.py` then: 2901 ok, the same extras and the same differing `autoexec.cfg` (not copied
  when the copy was made) as before the runs.

**Not tested, not done.**

- A real computer below the minimum, a 4K screen in the game, another language than English in the game (the
  translations are those of 2026-11-29, which the PoC showed in Japanese), the field install, the x86-64 beta's
  current build (the PoC runs of 2026-11-29 were on its build of 2026-11-12).
- `dist/README-native-loader.txt` still has the older graphics line (as above).
- Nothing pushed, merged or published: merging `problems-tab` into `main` publishes the package (the fixes part's
  module changed). ADR 0335's number assumes 0333 and 0334 land first; the CHANGELOG, ROADMAP, AGENTS.md, decisions
  index and handover index lines sit where the next work's lines will too.

### Merged and published (2026-12-03)

Merged with the weather and night-sun round (ADRs 0333, 0334) in `0e85a48b`; the full Release gate passed on the
merge (CTest 63/63, Python 29 + 29 + 2,624), and the combined package logged `menu scripts 9` in a copy of the public
build 27124575. Pushed to `main` as `94949052` and published as `0.0.0-dev.20261204005643+f5884e8c`
([sky-qol-report.md](sky-qol-report.md#published)).
