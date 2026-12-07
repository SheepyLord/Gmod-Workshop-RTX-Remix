# GitHub issues 26, 27, 29, 31 and 32 (2026-12-07)

A QoL round given by the coordinating session: issues 32 (RTX Water's simulation quality, and a higher setting),
31, 29, 27 and 26 of `SheepyLord/Gmod-Workshop-RTX-Remix`. Branch `qol-issues-32-26` in `out/worktrees/qi`, from
`origin/main` `23b8b4d8`, merged into `main` as `3c34f806` and published on 2026-12-07 as `0.0.0-dev.20261207191157+ef4cb62f` (item 3829070317) on the user's "Yes, merge and publish"; nothing
posted on GitHub. Claude did the round;
an Opus subagent wrote and built RTX Water's native patch, which Claude reviewed and tested in the game. PoC runs
01-08 under `out/qi/poc` of the worktree (git-ignored: probes, driver, evidence and screenshots).

## Issue 32: RTX Water's simulation quality ([ADR 0374](../decisions/0374-rtx-water-high-by-default-and-an-ultra-quality.md))

**What it was.** Wave detail (`rtx_water_interaction_quality`) defaulted to Medium with 30 wave updates a second.
With the native core both Medium and High drew the simulation's 16 nodes a 64-unit tile (4 units apart); High only
raised the vertex budget. 30 updates a second showed every other step of a simulation that steps 60 times a second.
The companion's first-run defaults (ADR 0020) already set the classic install's High and 60 once for package players,
so what most of them saw was High.

**What changed.**
- Defaults High and 60, a one-time move of a kept 2 or 30 (`rtx_water_defaults`), the menu's **Simulation quality**.
- **Ultra (4)**: with the native core, 32 drawn nodes a tile side near the camera (within 1400 units; 16 to 3200),
  120 simulation steps a second and a wave mesh every frame; without it, 16 cells out to 3200.
- RTX Water's third native patch, `packages/fixes/licenses/oversized-skinning/rtxwater/rtxwater-fine-detail.patch`
  (the subagent's; `source/rtx_water` tree `e727d372`): `Sim::sampleNodes` for n = 32 by Catmull-Rom interpolation,
  `Settings::step` with the per-step constants scaled, `SetWaves{ step }`, `RTXWaterNative.MaxDetail = 32`. Built
  into both modules with `build_modules.ps1 -Only rtxwater,rtxwater-classic` (`out/rw` in the main checkout):
  309,248 and 309,760 bytes, imported into the fixes part, `builds.json` and `tools/ci/pins.json` updated. The
  subagent's offline checks (`wavetest check`): n = 32 equals n = 16 at shared nodes and matches written-out
  Catmull-Rom weights to 3.5e-7; a ring's overshoot 0.023 units on a 1.45 peak; the energy front after 1 s 23.8,
  24.0, 23.8 units at 1/60, 1/120, 1/240 s; step changes mid-run stay finite; the default step gives byte-identical
  dumps with `/fp:precise`.
- The rate limiter now holds its cadence: 60 a second gave 48 at 144 frames a second.

**Found in the game.** Run 07: Ultra drew nothing new, its stats zero. The core's Lua input checks refuse an
`Update` whose budget is over 150,000; Ultra asked for 250,000. Ultra's budget is 150,000 now. Run 08 (gm_construct's
lake, crates dropped every 0.6 s, `fps_max 0`, 1280x720): High 8.73 ms a frame, worker 3.56 ms an update, 89,029
vertices on 357 tiles; Ultra 8.18 ms a frame, worker 8.53 ms an update (14.63 at most), 149,771 vertices on 139 tiles.
The new modules loaded (`MaxDetail` 32, Version 4), the defaults record was written.

**Left to the user.** High stays the default. Ultra could be the default for everyone or for the high performance
tier; it keeps one worker thread busy while waves are active, and in a scene with more waves than its budget it draws
fewer tiles than High (the far ones flat).

## Issues 27 and 29: Edit Bones and Ragdoll Mover under RTX ([ADR 0375](../decisions/0375-tool-overlays-drawn-over-the-path-traced-picture.md))

**Reproduced** with two frozen citizen ragdolls, GMod's Edit Bones (`widget_bones` and the `widget_bonemanip_*`
axes made by the server as the property does) and Ragdoll Mover from the user's own Workshop folder (copied into the
PoC for the runs and removed after), selected by the tool's own server `LeftClick`:

- Run 02 (as shipped): Edit Bones' bones drew; its move arrows did not draw at all; Ragdoll Mover's arrows drew, its
  rotation discs did not. With the render guard off (`nativeloader_guard 0`) the discs drew as white quad outlines;
  the console said `Material "ragdollmover/disc" uses unknown shader "screenspace_general"`.
- With GMod's widget pass moved to `PostDrawHUD` the arrows appeared.
- Run 04 (the companion file, first version): Ragdoll Mover's discs drew with `ragdollmover_disc_old 1`; Edit Bones'
  overlay drew 14 degrees of pitch low, `EyeAngles()` after the HUD answering another view. Run 05 (the main view
  from `RenderScene`): aligned. Run 06: the rotation disc and Ragdoll Mover's discs together.

**The fix**, `companion/nativeloader/lua/autorun/client/nativeloader_tool_overlays.lua` (RTX starts only): GMod's
widgets drawn after the HUD from the main view (back in the scene while `cl_drawhud` is 0); Ragdoll Mover's plain
discs for the session once its gizmo exists, put back at `ShutDown`.

**Model Hotloader characters (issue 29's second point)**, measured on the PoC's imported character (runs 03-06,
the Hotloader's `GetAlignmentProbe`): Ragdoll Mover selects the carrier and its gizmo sits on it; Edit Bones' bones lie
on the body; turning the right hand's fingers moved the character's fingers (carrier and mesh bones 0.00 units apart
after a 2-unit move; the zoomed shot shows the fingers curled). Not reaching the character: a bone's scale (the
native presentation is rotation and translation only) and the character's own bones beyond the carrier's 58
(hair, skirt, accessories), which are not Source bones. Both need the Model Hotloader's natives (the presentation
path, GPU skinning, the carrier's skeleton): proposed as a separate task, not done here.

**Not changed:** Ragdoll Mover's skeleton lines are `surface.DrawLine`, one pixel at the window's resolution with or
without RTX (the report's "very thin bones").

## Issue 26: translated model names ([ADR 0373](../decisions/0373-a-translated-model-name-keeps-its-original-beside-it.md))

The issue's screenshot showed Google Translate's words for Wuthering Waves characters' names in the library. As the
issue proposed, every place where a translated name stands for the model now shows `<translation> (<original>)`
(`names.EntryLabel`, `names.Both`): the library's rows, header and status, the scene list, the editors' titles, the
Workshop export and Static Prop lists, the NPC list and spawn icon labels. Not done: names a package supplies per
language (no manifest field for them).

## Issue 31: the MMD player's hidden debug windows ([ADR 0372](../decisions/0372-hidden-debug-windows-hide-the-actors-tags.md))

With the debug windows hidden, the tags above the actors (3D2D), their outlines (halos) and the build bar now draw
nothing and come back with the windows.

## Tests

Each new test fails on the earlier code (checked by running it on HEAD's files) and passes:

- `tools/tests/test_rtx_water_quality.py` + `rtx_water_quality_harness.lua` (defaults and their move, Ultra on new
  and old cores, High's 60 updates at 144 frames, the Lua path; the patch and build records).
- `tools/tests/test_tool_overlays.py` + `tool_overlays_harness.lua` (the widget pass, the hidden HUD, the main view,
  the release, Ragdoll Mover's setting, no RTX).
- `tools/tests/test_hotloader_names.py` + `hotloader_names_harness.lua` (the shipped `names.lua` with a cached
  translation; call sites).
- `tools/tests/test_motion_tab.py` scenario `debug_tags`.
- `test_optional_engine_lines.py` picks the engine-lines patch by its folder now that a third patch follows it.

Translations: "Simulation quality", "Ultra" and Ultra's help line in the six languages (`companion/i18n/addons`,
French "Ultra" recorded as reviewed-identical); "Wave detail" left the catalogs.

## Not done / for the user

- Replies on the GitHub issues: none posted. The merge and the upload were done on the user's "Yes, merge and
  publish" (the gate passed again on `3c34f806`, the commit pushed to `main`; item 3829070317 took
  `0.0.0-dev.20261207191157+ef4cb62f`).
- Ultra as RTX Water's default (see above).
- The Model Hotloader's bone scale and its characters' own bones for bone tools (issue 29's remainder).
- The Release gate, `tools\test.ps1 -Config Release` in `out/worktrees/qi` with `NL_FIXES_CLONE` set, passed on
  2026-12-07: repo conventions, 64 of 64 CTests, 2,745 Python tests (14 skipped), "All checks passed".
