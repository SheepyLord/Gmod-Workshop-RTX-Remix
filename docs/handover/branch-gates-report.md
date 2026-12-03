# The RTX fixes on the public branch (2026-12-03)

The user's report of 2026-12-03, with a screenshot of the RTX Remix tab: "The lights menu went missing in the RTX remix
menu", and a Lua error, `lua/derma/derma_gwen.lua:14: attempt to index local 'tex' (a nil value)` (`Menu_Strip`, from
`lua/skins/default.lua:1060`). Package only; worktree `out/worktrees/stut`.

| | |
|---|---|
| The Lights pages | Fixed: [ADR 0329](../decisions/0329-the-rtx-fixes-tell-the-64-bit-game-by-its-architecture.md) |
| The Derma error | Found, not fixed: a race under queued rendering with the RTX fixes' native module; the user's decision |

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
around the skin's painting would hide the skin's error only. Left for the user's decision.

## Evidence and what was changed outside the repository

- `out/gwen/ev/<run>/console.log` and `session.json` (`vanilla`, `rtx1`, `rtx2`, `rtx3`, `rtx_noaddons`, `nofixes`,
  `calls`, `queue0`, `queue0b`, `others`, `fixed1`, `fixed2`), the probes `out/gwen/probe_branch.lua`,
  `out/gwen/zz_gwenframes.lua`, `out/gwen/block.lua`.
- The copy `GarrysMod_Main` got the loader, the probe files `lua/autorun/client/zz_gwenframes.lua` and
  `lua/autorun/!!!!!!gwen_block.lua`, `data/gwen_block.txt`; they were removed and the loader uninstalled at the end.
  The user's field game was running and was not touched.
