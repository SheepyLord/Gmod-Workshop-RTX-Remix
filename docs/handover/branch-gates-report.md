# The RTX fixes on the public branch (2026-12-03)

The user's report of 2026-12-03, with a screenshot of the RTX Remix tab: "The lights menu went missing in the RTX remix
menu", and a Lua error, `lua/derma/derma_gwen.lua:14: attempt to index local 'tex' (a nil value)` (`Menu_Strip`, from
`lua/skins/default.lua:1060`). Package only; worktree `out/worktrees/stut`.

| | |
|---|---|
| The Lights pages | Fixed: [ADR 0329](../decisions/0329-the-rtx-fixes-tell-the-64-bit-game-by-its-architecture.md) |
| The Derma error | A race under queued rendering with the RTX fixes' native module; fixed in it at the user's "Fix the GetTexture race in the native module too": [ADR 0331](../decisions/0331-the-rtx-fixes-find-material-variables-off-the-main-thread-without-the-symbol-search.md), [below](#the-fix-in-the-native-module) |

## The Lights pages

Steam's content log shows the user's game moved to the public branch at 04:48 that day (build 25375506, `BetaKey`
"public"). The screenshot's Rendering category also lacked ToPBR, Imported game PBR and Auto-Categorization. All of
these, and the Lights category's six pages, are behind the same test in the RTX fixes' Lua:
`BRANCH == "x86-64" or BRANCH == "chromium"` (34 tests in 30 files of `packages/fixes/.../addons/remixbinary/lua`).

`BRANCH` follows the beta the Steam account has chosen. A copy of the public build without the loader, with the
account on the public branch (`out/gwen/ev/vanilla`): `BRANCH` "unknown", `jit.arch` "x64". RESEARCH.md had recorded
"x86-64" for the same build, read while the account was still on the x86-64 beta; it now carries the correction.

The fix: every test reads `jit.arch == "x64"`. `cl_rtx_settings.lua` had also taken the public branch's game for
32-bit and run `rtx_lightupdater 1` (a saved setting: the Remix API lights off) at every start; off the x86-64 beta it
now puts it back to 0 once and records `rtx_lightupdater_branch_reset 1`.

Checked in the copy of the public build (`<SteamLibrary>\steamapps\common\GarrysMod_Main`, loader from this worktree,
the package built here and allowlisted as a local file), gm_construct, a probe in `lua/autorun/client` of the copy:

| Run | Package | `PopulateToolMenu` hooks | `rtx_lightupdater` after |
|---|---|---|---|
| `fixed1` | the indexed fixes before the change (the build takes `packages/` through its index: an edit needs `inputs.py import`) | 15: no `RemixAPILights`, `RTXFlashlight_Menu`, the three wrappers' menus, `RemixRTLight_ToolMenu`, `RTXOptionsClient_ToPBR`, `RTXImportedGamePBR`, `RTXOptionsClient_AutoCategorization` | 1 |
| `fixed2` | this change | 24, those nine back | 0, `rtx_lightupdater_branch_reset` 1 |

Tests: `rtx_settings_harness.lua` plays the public branch (the pages present; a saved 1 reset once, a 0 left, nothing
after the reset) and fails on the old file; `test_fixes_selection.py` fails on a `BRANCH` test for the 64-bit game in
the add-on's Lua.

## The Derma error

`derma_gwen.lua:14` reads `mat:GetTexture("$basetexture")` of the skin's material (`gwenskin/GModDefault.png`) each time
a skin part is painted; nil there is the error. The earlier main-branch sessions saw it once per start in the public and
dev copies (main-branch-report.md, loader-next-report.md) and took it for the game's.

Measured in the same copy, a probe reading the skin's texture each `Think` for 40 s after the client's start:

| Run | What ran | Reads of nil |
|---|---|---|
| `vanilla` | no loader | 0 (two reads) |
| `rtx_noaddons` | loader and runtime, `-noaddons` (no package add-on) | 0 of 9,390 frames |
| `rtx2`, `fixed2` | the package | 13 of 4,678 frames; 12 of 5,019 |
| `nofixes` | the package, `require` of the fixes' module refused | 0 of 4,925 |
| `queue0b` | the package, `gmod_mcore_test 0` and `mat_queue_mode 0` all through | 0 of 3,642 (and of every other material probed) |

- **Not the skin alone.** `others`: in 4,000 frames `vgui/white` read nil twice, `gui/gradient` twice,
  `concrete/concretefloor001a` and `models/debug/debugwhite` once, the skin 17 times, each at its own moment. The
  material's `$basetexture` string stays. A Lua wrapper on every `IMaterial` setter and `ITexture` download caught no call
  on the skin's material, and no Lua function of the fixes' module ran only in those frames.
- **A race.** Queued rendering on and the fixes' module loaded are both needed. The module's texture tracker hooks the
  render thread's `IMatRenderContext::Bind` (`EnsureBindHook` moves the hook to the immediate context) and, for every
  bind, reads the material's `$basetexture`, `$basetexture2`, `$detail` and `$bumpmap` through `FindVar` and
  `GetTextureValue` there (`source/d3d9_texture_tracker.cpp`, `GetMaterialTexture`, `SetCurrentMaterial`), while game
  Lua reads the same materials on the main thread. Which shared state the two collide on is not known; the tracker is the
  suspect, not proven.
- **Not probed:** the x86-64 beta's build of the module (the PoC). The earlier x86-64 sessions had no such Lua error,
  but nobody read every frame there.

Any add-on that reads a material's texture in Lua can meet the nil in such a frame, not only the skin. A fix belongs in
the fixes' native module (the tracker reading what it needs on the main thread, or not reading material variables on
the render thread): a native patch, both builds of the module rebuilt, and runs on both engine lines. A Lua guard
around the skin's painting would hide the skin's error only. Left for the user's decision; they chose the native fix.

## The fix in the native module

The user's answer: "Fix the GetTexture race in the native module too". The fixes' twenty-second native patch,
[render-thread-vars](../../packages/fixes/licenses/oversized-skinning/render-thread-vars/README.md)
([ADR 0331](../decisions/0331-the-rtx-fixes-find-material-variables-off-the-main-thread-without-the-symbol-search.md)),
both builds of the module.

**The mechanism.** `IMaterial::FindVar` names its variable through the material system's symbol table; the Source
SDK's `CUtlSymbolTable::Find` keeps the string it searches for in a member of the table while it walks, under a read
lock only, so two threads searching at once can miss. The engine's render thread does not search (its shaders keep
tokens); the fixes' texture tracker did, for every bind and texture set on the render thread, and the material
pipeline did for its names when the tracker's hooks ran it.

**The change, in three steps, each measured in the copy of the public build** (gm_construct, the probe of each
`Think`: the skin's texture once a frame for 40 s, and the skin and seven other materials for 4,000 frames):

| Build | Runs | The skin, once a frame | Eight materials a frame |
|---|---|---|---|
| Published module | `rtx2`, `fixed1`, `fixed2`, `calls`, `others` | 4-13 misses a run, 44 in 24,095 frames | 23 in the one run with this probe |
| Variables found off the main thread by the material's own parameters (no table search) | `after1`-`after3` | 0, 0, 0 | 2 (both while the map loaded), 0, 5 |
| ... and nothing for a material not precached (reading its texture would precache it there, and the engine's precache searches) | `g1`-`g3` | 0, 0, 0 | 3, 0, 1 |
| ... and a material by name off the main thread only when loaded (the pipeline's and categorisation's retries asked for names, and `FindMaterial` loads a missing one there) | `m1`-`m3` | 0, 1, 0 | 4, 0, 0 |
| The final build with switches for the remainder's search: the fixes' model reload off (`nr1`, `nr2`), the pipeline's processing off (`np1`-`np3`), the player copy off (`pp1`-`pp3`) | 8 | 0 in seven, 1 in one | 0, 1; 0, 9, 0; 0, 0, 2 |
| The module refused (`require` blocked), the rest of the package on | `nofix_o1`-`nofix_o5` | 0 in all | 0 in all |
| The module refused, four materials' textures and a value set from Lua every frame and recomputed every 30 | `setters1`, `setters2` | 0, 0 | 0, 0 |

Over the final build's eleven runs the skin read nil twice in 88,106 frames, against 44 in 24,095 (one in about 550)
with the published module, and the eight-material probe missed 16 times in 44,000 frames against 23 in 4,000. No
Lua error in any of those runs. The remainder still needs the fixes: none in seven runs with the module refused. It is
not the fixes' model reload, the pipeline's own processing, the player copy, or Lua setters; which of the module's
other paths still searches was not found.

**The x86-64 build** (a copy of build 27102206 on another disk, with the same probe): the published module 0 misses in
two runs (`xold3`, `xold4`), the patched one 0 in two (`x1`, `x2`); RTX on, the module open, the Remix API ready, no Lua
error, normal quits. The race shows on the public branch's engine; the earlier x86-64 sessions never met the error.

**Built and checked:** both modules with `tools/ci/build_modules.ps1 -Only fixes,fixes-classic` (the pins' 22 patches
give `fixes.patched_tree`), `test_engine_lines.py` on the built images (names, engine guards, provenance),
`test_render_thread_vars.py` (the complete files against both sides of the patch, no direct `FindVar`, `FindVarFast` or
loading `FindMaterial` left in the patched sources, the MSVC regression), `test_ci_tools.py`'s replay of the 22 patches.
ToPBR's material reading runs on the main thread (`PumpSnapshots`), so its answers do not change.

## The user's report after the fix: the spawn menu

The user, with ADR 0331's package: opening the spawn menu still raised `derma_gwen.lua:14` (and `:66`, `:95`) from the
menu bar, scroll bars, a check box, a number box and a category header, beside a remaster's `[Light2RTX] Cleared all
RTX lights` (printed at a map's start and 20, 40 and 60 s after it). Their game had the patched module and had moved to
a new public build, 27124575, at 13:29 that day.

| Run | What | Result |
|---|---|---|
| `s1` | A copy of build 27124575 (`GarrysMod_Pub27124575`, outside the Steam library), the package, the spawn menu opened three times and the context menu once | no Derma error; the skin read nil twice, while the map loaded |
| `ws1` | The same with 790 of the user's 823 Workshop add-ons mounted | no error; three nil reads while loading |
| `pv1`-`pv3` | The Model Hotloader's library with a character selected, its preview drawn by the native renderer (whose `executeItem` looks up 17 shader constants with `FindVar` on the render thread for each part) | the preview drew; no miss |
| `gwen-field1` | The user's game (the stutter round's field runner on a hidden desktop, settings put back), gm_construct with its remaster, the same menu probe | no miss, no error |
| `r1`-`r3` | The copy, eight materials read each frame for 4,500 frames, raw and through the wrapper below, the spawn menu opened twice | raw 7, 3, 2 misses in 36,000 reads; wrapped none; no Lua error |

Each error of the burst is a separate skin part, as single missed reads give, and the spawn menu paints hundreds a
frame. [ADR 0332](../decisions/0332-a-transient-gettexture-nil-is-asked-again.md): with the fixes' module open,
`cl_rtx.lua` wraps the client's `IMaterial:GetTexture`, a nil asked again at most twice. The remainder's source is
still not known; the Model Hotloader's per-draw `FindVar` stays as it is (no miss measured with it).

## Evidence and what was changed outside the repository

- `out/gwen/ev/<run>/console.log` and `session.json` (`vanilla`, `rtx1`, `rtx2`, `rtx3`, `rtx_noaddons`, `nofixes`,
  `calls`, `queue0`, `queue0b`, `others`, `fixed1`, `fixed2`, and for the native fix `after1`-`after3`, `g1`-`g3`,
  `m1`-`m3`, `nr1`, `nr2`, `np1`-`np3`, `pp1`-`pp3`, `nofix_o1`-`nofix_o5`, `setters1`, `setters2`; the x86-64 copy's in
  `out/gwen/evx`), the probes `out/gwen/probe_branch.lua`,
  `out/gwen/zz_gwenframes.lua`, `out/gwen/block.lua`.
- After the user's report: `out/gwen/evp` (`s1`, `ws1`, `pv1`-`pv3`, `dbg1`, `r1`-`r3`), the field run in
  `out/stutter/runs/gwen-field1` (its own part of the console only), the probes `out/gwen/zz_spawnmenu.lua`,
  `zz_preview.lua`, `zz_retry.lua`. A copy of build 27124575 outside the Steam library (`GarrysMod_Pub27124575`, its
  manifests kept in `out/gtr/manifests`) got the loader, the package, the probes and, for the preview runs, one
  character of the user's library; all removed, the loader uninstalled, and the copy verifies against the build.
- An x86-64 test copy outside the Steam library (`GarrysMod_X64`) got the loader, the package and the probe for four runs; the loader
  was uninstalled and the copy verifies against build 27102206's manifests.
- The copy `GarrysMod_Main` got the loader, the probe files `lua/autorun/client/zz_gwenframes.lua` and
  `lua/autorun/!!!!!!gwen_block.lua`, `data/gwen_block.txt`; they were removed and the loader uninstalled at the end.
  The user's field game was running and was not touched.
