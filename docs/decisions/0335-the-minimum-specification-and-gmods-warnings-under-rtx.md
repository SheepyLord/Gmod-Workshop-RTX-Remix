# 0335. The minimum specification in the main menu, and GMod's warnings under RTX

- **Status** Accepted 2026-12-03: the user's two requests of 2026-11-29, "The problem section shows 8 Hardware and
  configuration warnings, when RTX remix is on they can be dismissed (hidden or add a note telling user that they does
  not matter)." and "Add another tab in the main menu, if user's spec does not match our minimum spec, display a
  dismissible warning and tell user that their hardware is not supported and is expected to break.", with the minimum
  specification: Windows 11 64-bit; Intel Core i5-10600K / AMD Ryzen 5 5600X; at least 16 GB of installed RAM; at least
  8 GB of video memory: NVIDIA GeForce RTX 3060 8 GB Laptop GPU / AMD Radeon RX 6700 XT 12 GB; their answer of
  2026-11-29 to the question where the warning goes, "Tab only" (the tab in GMod's Problems window, the warning there
  with a Dismiss button, counted on the menu's warning sign, no card at start); and their request of 2026-12-03 to have
  it: "We had worked on this before, but currently the problems menu does not have a description saying the 8 issues
  are not a problem (or hiding the 8 issues shown)." The work of 2026-11-29 had stayed on a branch; it was brought onto
  `main` as built ([requirements-report.md](../handover/requirements-report.md)).
- **Scope** Package only: the companion's menu script `nativeloader/menu/requirements.lua` (new) and its translations,
  the guide's "What your computer needs", the render guard's list of the package's Lua; the RTX client module's menu
  API (`loader/client`: `system_facts.cpp`, `module.cpp`; `gmsv_nlrtxclient_win64.dll` ships in the fixes part, as for
  [ADR 0260](0260-the-package-says-when-the-disk-is-too-full-for-updates.md)); README.md's requirements. No loader
  (`winmm.dll`, `wsock32.dll`) change.

## Context

**GMod's warnings.** GMod's main menu counts problems on its warning sign (bottom right) and lists them in its Problems
window (`garrysmod/lua/menu/problems/problems.lua`, `problems_pnl.lua`). In every RTX start it lists eight, which the
user's screenshots show:

- four hardware warnings, checked once when the menu starts: no Pixel Shaders 1.4, no Pixel Shaders 2.0, no Vertex
  Shaders 2.0, no HDR. The Remix runtime gives Source no shaders on purpose (`d3d9.shaderModel = 0`): Source then draws
  fixed-function, which Remix path traces;
- four configuration warnings, checked every second: the DirectX level 80 (`render.GetDXLevel()` under those
  capabilities; GMod accepts only 90 and 95), specular reflections off and bump mapping off (each with a **Quick fix**
  that sets it back to 1) and multicore rendering on: the RTX package's session settings (`mat_specular 0`,
  `mat_bumpmap 0`, `gmod_mcore_test 1`, the RTX fixes' `autoexec.cfg`, written by the loader into
  `cfg/nativeloader_session.cfg`).

None applies to an RTX start, and the two Quick fixes would undo RTX settings. GMod's menu files are Steam's (AGENTS.md
rule 2), but its functions are globals of the menu state, where the RTX client module runs the companion's menu
scripts ([ADR 0133](0133-the-multiplayer-notice-in-the-companion.md)): `FireProblem(problem)` adds a problem under its
`id` (or its text, the hardware ones), `ClearProblem(id)` removes one and recounts, and the window is a control table,
`ProblemsPanel`, that `vgui.Create` merges into each window it makes before calling its `Init`. The public branch the
user's game moved to on 2026-12-03 (build 27124575, `gmod_win64.exe`) has the same globals, control table and main
menu function at the same lines as the x86-64 build the work was first made on.

**The minimum specification.** README.md's requirements (the user revised them on 2026-11-28) name the same processors
and memory; its graphics row said "NVIDIA GeForce RTX 3060 or newer, AMD Radeon RX 6000 series or newer", wider than
the user's AMD example. Menu Lua has no Windows build, processor or installed memory; the loader's start-up report has
the usable memory, the largest video memory and the largest NVIDIA adapter only (no AMD adapter's name). The loader's
own diagnostics panel reads all of it, but in the menu's JavaScript, which `winmm.dll` builds, and older loaders
differ; a loader change needs the user's approval.

## Decision

1. **The eight warnings are left out in RTX starts.** The companion's menu script wraps `FireProblem` and
   `ClearProblem` in memory: the eight ids are not added (GMod's later checks keep them out, Quick fix included), the
   ones raised before the script ran are cleared (GMod recounts, so the warning sign no longer counts them), and every
   other warning stays as GMod shows it. A timer every five seconds wraps them again after GMod's menu Lua is loaded
   again. Of the user's two choices this is "hidden", with the note: the RTX Remix tab below says why they are left out
   and lists, in GMod's own words, the ones left out in this start. A note on each entry instead would have kept the
   count and the Quick fix buttons.
2. **"Another tab": an RTX Remix tab in GMod's Problems window**, after Lua Errors, Problems and Permissions (the
   script wraps `ProblemsPanel`'s `Init`): this computer against the minimum specification, part by part (meets, below,
   or could not be checked; what it has; the minimum), the warning when it is below, and the note of point 1. The
   reading was asked: the user chose "Tab only" over a card at start and over both.
3. **The dismissible warning sits in that tab and counts on the main menu's warning sign**, in an RTX start on a
   computer below the minimum in any part (a part that could not be checked never warns); no card opens over the main
   menu:
   - in the tab, that the hardware is not supported and RTX Remix is expected to break (crashes, missing images, very
     low frame rates), with **Dismiss**; dismissed, a note and **Show the warning again**;
   - on the warning sign, one more at GMod's yellow (severity 1) until it is dismissed: the script wraps the main menu
     panel's `SetProblemCount` (GMod sends its count there from `problems.lua`'s locals) and sends GMod's count again,
     made from its globals `ErrorLog` and `Problems` as `RecountProblems` makes it, when the warning changes;
   - the warning sign opens the window on the RTX Remix tab while the warning is on (a wrapper of the global
     `OpenProblemsPanel`, which the menu's JavaScript calls); Lua errors still come first, as GMod orders them;
   - Dismiss keeps the set of parts that fall short (a menu cookie), so a computer that falls short in another way, or
     in fewer ways, is warned again. Counting the warning as a GMod problem instead (`FireProblem`) would have listed
     it in GMod's Problems tab too, where the user did not want it.
4. **The rules**, chosen to tolerate how Windows reports sizes and to name generations, not benchmarks:
   - **Operating system:** Windows' real version (`RtlGetVersion`), build 22000 or later (Windows 11).
   - **Processor:** at least 6 physical cores (the two named chips have 6) and the named chips' generation or newer:
     AMD's CPUID family 25 (0x19, Zen 3, the Ryzen 5 5600X's) or later, which also places the Zen 2 chips sold as Ryzen
     5000 and 7000 below; Intel's Core generation from the brand string, 10th or later (`i5-10600K`, `12th Gen ...
     i7-12700K`; Core Ultra and the Core 3/5/7 names count as later). This is the rule the user's two names imply; it
     places older 8-core chips (an i9-9900K, a Zen 2 Threadripper) below although some are about as fast, and a player
     can dismiss the warning for good. An Intel name without a Core generation (Xeon) with 6 cores or more, and other
     vendors, could not be checked.
   - **Memory:** the installed total the firmware reports (`GetPhysicallyInstalledSystemMemory`) at least 15 GiB (16 GB
     installed reads exactly 16 GiB there, while Windows can use less, about 2 GB less with integrated graphics); when
     Windows cannot tell, the usable memory at least 13.5 GiB.
   - **Graphics card:** some adapter with at least 7 GiB of dedicated video memory (an 8 GB card reads about 7.8 GiB;
     a 32 GB card read 32,187 MiB; a 6 GB card at most 6 GiB) and a model of the named cards' class or newer: GeForce
     RTX 3060 and up in the 30 series, any GeForce RTX of the 40 series and later (the 4050 and 3050 fall to their
     memory or class), professional RTX cards by their memory; Radeon RX 6700 and up in the 6000 series (the user's RX
     6700 XT; README's "RX 6000 series" is narrowed to it), RX 7600 and up in the 7000 series, RX 9060 and up in the
     9000 series, Radeon PRO W alike. The RTX 20 series and its Quadro and TITAN cards, the RTX 3050, GTX, GT and MX
     cards, the RX 6650 XT and lower, RX 5000 and older Radeon cards, integrated Radeon graphics, Intel graphics (not in
     the specification) and other adapters are below; a later Radeon numbering could not be checked.
5. **The facts come from the RTX client module**: a new menu API function, `system()`, reads Windows' version, the
   processor (brand string, vendor, CPUID family and model, physical cores, threads), the installed and usable memory
   and each hardware graphics adapter (DXGI, as the loader reads them) when the script asks, in the menu realm only,
   taking nothing from Lua. With an older module the script compares what the loader's report has (usable memory, the
   largest NVIDIA card) and leaves Windows and the processor unchecked.
6. **The same minimum everywhere players read it**: README.md's graphics row names the two cards, the in-game guide's
   "What your computer needs" states the whole minimum (it said RTX 20 cards and Intel Arc were enough), and the tab
   is translated into the companion's six languages. Console commands print the facts and verdicts, count the warning
   again after Dismiss, open the tab, and preview a sample computer below the minimum (counted, its Dismiss kept
   nowhere) until `off`.

## Consequences

- In an RTX start the main menu's warning sign counts only real problems and, below the minimum, the warning, and the
  Problems tab no longer offers Quick fixes that would undo RTX settings. Without RTX, GMod's menu is unchanged (the
  script never runs).
- A player below the minimum sees the warning sign count it at every RTX start until they dismiss it, and the window
  opens on the tab that says what falls short; nothing pops up and nothing is blocked.
- If a GMod update renames those problems or rebuilds its Problems window or main menu, the filter matches nothing
  (the warnings show again), the tab is left out with one console line, or the warning is not counted; nothing else is
  affected.
- New hardware generations need the rules updated: a later Radeon numbering, an Intel name without a generation and
  an unknown vendor are "could not be checked" and never warn; NVIDIA's later RTX series meet the class by rule.
- The loader's release bundle guide (`dist/README-native-loader.txt`) still has the older graphics line; it ships with
  the next loader release, not with the package.
