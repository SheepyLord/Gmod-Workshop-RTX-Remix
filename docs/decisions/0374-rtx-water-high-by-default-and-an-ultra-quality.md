# 0374. RTX Water: High by default and an Ultra simulation quality

- Status: Accepted 2026-12-07, for GitHub issue 32 ("Water Simulation Quality is too Low in the Default Setting"),
  the user's own issue, which the coordinating session gave this round with "also allow a higher water simulation
  quality setting for RTX Water" and "keep its defaults unless an issue asks otherwise and add the higher quality as
  a choice".
- Builds on [ADR 0319](0319-rtx-water-and-the-debug-module-on-both-engine-lines.md) (RTX Water's native core on both
  engine lines).

## Context

RTX Water's spawn-menu choice **Wave detail** (`rtx_water_interaction_quality`, 1-3) set how finely the wave tiles
are drawn and their vertex budget; the add-on's default was Medium (2) with 30 wave updates a second
(`rtx_water_interaction_rate`). With the native core the waves are a height field of 4-unit cells, 16 a 64-unit tile
side, stepped 60 times a second (`source/rtx_water/wavesim.h`): Medium and High both drew those 16 nodes, so High
only raised the budget, and 30 updates a second showed every other simulated step. The companion's first-run
defaults (ADR 0020) already give the RTX package's players the classic install's High and 60 once, so the drawn
detail they see is High's.

## Decision

1. **Defaults.** The add-on's defaults are High (3) and 60 updates a second. A game that still holds an old default
   (2, or 30) is moved once; `rtx_water_defaults` (archived, set by the game, not reset by `rtx_water_reset`)
   records the version, so a value set afterwards stays, and a value that was never a default stays.
2. **Ultra (4)**, a fourth choice; the menu calls the setting **Simulation quality**, with a line saying what Ultra
   does. With the native core:
   - The tiles near the camera are drawn with 32 nodes a side, 2 units apart, between the simulation's nodes
     (`Sim::sampleNodes` for n = 32: Catmull-Rom heights from the 4x4 cells around, slopes its derivative; nodes on
     a cell keep the simulation's values exactly). Full detail within 1400 units, half (16 nodes) to 3200, where
     High stops at 900 and 2200.
   - The simulation steps 120 times a second (`SetWaves{ step = 1/120 }`); the per-step constants scale so the
     water behaves the same per second at any step.
   - The wave mesh is updated every frame.
   - These come from a third patch on RTX Water's native source, `rtxwater-fine-detail.patch`, built into both
     modules (`gmcl_rtxwater_win64.dll`, `gmcl_rtxwaterMain_win64.dll`). The module says it can do them with
     `RTXWaterNative.MaxDetail = 32`; Lua asks an older core for neither 32 nodes nor a step, so a package newer than
     its module draws High's detail out to Ultra's distances.
   - The vertex budget is 150,000, the most the core's Lua input checks accept: in the first PoC run a budget of
     250,000 had every update refused and the waves frozen.
   - Without the native core, Ultra draws High's 16 cells a tile out to Ultra's distances.
3. **The update rate keeps its cadence.** The next update was timed from the frame that made the last one, so
   60 a second gave 48 at 144 frames a second; it is now timed from the last update's due time (after a pause, from
   now).
4. **High stays the default.** Ultra costs the native core's worker thread about 8.5 ms per update (mean, 14.6 ms
   at most) in a stress scene, crates dropped into gm_construct's lake every 0.6 s, against 3.6 ms for High; the game
   thread's frame time did not rise (8.2 ms with Ultra, 8.7 ms with High, in the PoC on this machine's GPU). Whether
   Ultra should be the default for everyone, or for the high performance tier, is left to the user.

## Consequences

- Players who never chose get High and 60 even where the first-run defaults did not reach them; the drawn surface
  near the camera is finer only with Ultra.
- In a scene with more waves than the budget holds, Ultra draws fewer tiles than High (139 against 357 in the stress
  scene), the farther ones flat: the budget goes to the near tiles at 32 nodes first.
- Ultra keeps one worker thread busy while waves are active; calm water costs nothing, as before.
- Tests: `tools/tests/test_rtx_water_quality.py` with `rtx_water_quality_harness.lua` (the shipped Lua under a
  stand-in core; fails on the earlier Lua), the native patch's own `wavetest check`, and PoC runs 07-08
  ([report](../handover/qol-issues-26-32-report.md)).
