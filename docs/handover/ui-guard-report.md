# UI drawn in the 3D scene no longer ends path tracing (2026-12-20)

The user's report of 2026-12-20, in their own game: "In the active game session, the RTX render is wrong, please find
out the cause." After the cause was found: "Extend the guard to avoid similar situations which broke RTX. This is one
issue which had been confusing me a lot and we found the cause. Since this is a path other addons might take to broke
the entire RTX rendering." Decision: [ADR 0431](../decisions/0431-ui-drawn-in-the-3d-scene-keeps-path-tracing.md).
Branch `rtx-ui-guard`; runtime fork branch `claude/ui-world-draws` (`771b6a06c`, patch 0143).

## The cause, in the user's game

The user's OMV Dijiang remaster with the map's own sky and 3D skybox showed a white void where walls and sky were, the
character flat and washed out. The Advanced MMD Animation Player had an NPC assigned to a dance; its tag over the
actor (`MMDVMDNPCAssignedActorLabels`, `PostDrawTranslucentRenderables`, `cam.Start3D2D` with `draw.RoundedBox` and
`draw.SimpleText`) ran twice a frame, in the 3D skybox pass `(false, true, true)` and the main view
`(false, false, false)`. Live A/Bs through the debug probe route in that game (the hook swapped for 8 s and the same
function put back, a Source `jpeg` 3 s in): without the tag in the skybox pass the world was path traced again and
the view model still flat; without it in every pass everything was path traced, the toolgun screen 29 fps against 10.

Why: the runtime takes a draw for UI, composites the path-traced image there and rasterizes the rest of the frame, for
an orthographic fixed-function draw, or for **any draw with a texture of `rtx.uiTextures` bound, whatever its
projection**. The package's list holds `gui/corner8` (`0x6B418C05126CC199`), the corner of every `draw.RoundedBox` up
to a radius of 8 (the other two identified: `icon16/bullet_arrow_down.png`, `games/16/garrysmod.png`; 15 match no
texture of GMod's VPKs). The tag's first corner in the 3D skybox pass, which comes before the world, made the whole
frame the rasterized picture.

## What changed

1. **Runtime patch 0143**, `rtx.uiTexturesScreenSpaceOnly` (default True): a draw with a perspective projection is in
   the world; a UI texture no longer makes it UI. `d3d9_rtx.cpp`'s `isRenderingUI`, the option, its `RtxOptions.md`
   row. Built `d3d9.dll` 635,440,640 bytes, SHA-256 `47abd54c...4573f`; 716 shader declarations checked.
2. **The 3D skybox pass**, `companion/nativeloader/lua/autorun/client/nativeloader_view_model_pass.lua`: told by the
   renderables hooks' third argument; add-ons' 2D drawing into the screen there (`surface` in `cam.Start2D` or
   `cam.Start3D2D`, the screen quads) is left out and named once (`[nativeloader] RTX scene: ...`), the add-on's file
   and line past GMod's own `draw.lua`, Derma and skins.
3. **The scene composited before the HUD**: at `PreDrawHUD`, the screen bound, once a frame, a one-pixel draw with
   alpha 1 of 255 in `cam.Start2D`, which the runtime takes for UI. Not while VR runs.
4. **The render guard's dispatcher** passes the event's arguments to its `BeforeEvent` steps.
5. `nativeloader_guard_scene_ui 0` turns 2 and 3 off.

## Tests

- `tools/tests/test_view_model_pass.py`: 33 tests (17 of ADR 0385, 16 new: the skybox pass from hooks and from the
  dispatcher, `bDrawingSkybox` not taken for it, small targets, the switch, the reset at the next frame and at the view
  models, the composite after the effects with colour and alpha multiplier put back, once a frame, not in VR, not into
  a target, after the moved reads, naming past `draw.lua`). The render guard's suites: `test_render_guard` 40,
  `test_lua_guards` 8, `test_render_guard_addons` 25, `test_engine_guard_lua` 7, all passing.
- **In a game**: a copy of the public build (`GarrysMod_Main`, build 25375506), the loader from this branch and a
  package built from it, gm_construct with its own sky and 3D skybox (`nativeloader_sky_here map`), single-player with
  `-insecure` and `sv_cheats 1` so the debug module could switch the runtime rule within the session
  (`RTXDebug.Remix.SetConfig("rtx.uiTexturesScreenSpaceOnly", "False", "True")`). Probe `out/uig/ui_guard_probe.lua`;
  evidence `out/uig/ev/01-guard` and `03-guard-final` (window captures, Source jpegs, console):

  | Step | Rule (0143) | Scene guard | Picture |
  |---|---|---|---|
  | s01 base | on | on | path traced, the 3D skybox's buildings, the physics gun |
  | s02 a tag like the player's | on | on | path traced, the gun too; the tag a pale panel in the world |
  | s03 | off | on | the world path traced (skybox pass left out), the gun rasterized (the main view's tag) |
  | s04 | off | off | **the user's picture**: the whole frame rasterized, the skybox tag a huge translucent sheet |
  | s05 | on | off | path traced: the rule alone keeps the frame |
  | s06 a 2D overlay in the skybox pass | on | on | path traced, the overlay left out |
  | s07 | on | off | the world black, the overlay drawn: 2D in the skybox pass, which only the scene guard stops |
  | s08 a tilted 3D HUD in `HUDPaint` | on | on | the HUD drawn over the path-traced picture |
  | s09 | on | off | the HUD path traced into the world as a pale panel: why the composite is needed |

- **GMod's order of a frame's render events** (measured, `out/uig/order_probe.lua`, run `02-order`): `PreDrawEffects`,
  `RenderScreenspaceEffects`, `PostDrawEffects`, `PreDrawHUD`, `HUDPaintBackground`, `HUDPaint`. The first build
  composited at `RenderScreenspaceEffects`, before `PostDrawEffects`; it now composites at `PreDrawHUD`.

## Known limits

- **A label in the world looks plain under RTX.** Path traced, its box takes the runtime's vertex colour normalised as
  baked lighting (`rtx.vertexColorIsBakedLighting`), so a dark box comes out pale and small text is lost: a pale
  panel. Text drawn without a box was always path traced like this. Drawing labels over the picture instead would show
  them through walls: the runtime does not rasterize what it path traces, so the game's depth buffer holds no world.
- 2D (orthographic) drawn into the screen before the view models still ends path tracing there (ADR 0385, named).
- An entity in the 3D skybox drawing 2D between the skybox's renderables hooks is covered; one drawing it from a hook
  library's dispatch (DLib, ULib) may see the pass a callback late, as ADR 0385's steps do there.
- Not tested: VR (the composite stands aside while `NLVR` is set), the dev branch, multiplayer.
