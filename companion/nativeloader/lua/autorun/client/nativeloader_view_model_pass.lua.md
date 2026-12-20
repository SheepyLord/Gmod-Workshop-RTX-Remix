# nativeloader_view_model_pass.lua

Keeps add-ons from ending path tracing before or inside the player's view models
([ADR 0385](../../../../../docs/decisions/0385-path-tracing-through-the-view-models.md), the QoL round of 2026-12-10,
items 7 and 9) and in the 3D skybox pass, and composites the path-traced image once the 3D scene is drawn
([ADR 0431](../../../../../docs/decisions/0431-ui-drawn-in-the-3d-scene-keeps-path-tracing.md), the user's report of
2026-12-20). Client realm of an RTX start; nothing in a start without RTX.

The RTX runtime path traces a frame up to its first 2D draw into the screen (or a target of the screen's size) or its
first read of the screen, and rasterizes everything drawn after it ([RESEARCH](../../../../../docs/RESEARCH.md), R25). A
read or 2D draw before the view models therefore leaves the gun and hands unlit and a magnified ARC9 scope's lens black;
one between a gun and its attachments lays the attachments over the gun out of place. The RTX fixes' ARC9 patch moved
ARC9's own reads after the view models (ADR 0136); this does it for every add-on.

## What it does

From a frame's `PreRender` until its view models are drawn (`PreDrawEffects` with the screen bound, the main view; a
`render.RenderView` into a target runs those hooks too and changes nothing):

| Call | Before the view models (`world`) | While they are drawn (from `PreDrawViewModels`, `view`) |
|---|---|---|
| `render.UpdateScreenEffectTexture`, `UpdateRefractTexture`, `UpdatePowerOfTwoTexture`, `UpdateFullScreenDepthTexture`, `CopyRenderTargetToTexture`, the screen bound | made after the view models, in order (at most 64 a frame; more are made at once) | the same |
| `render.DrawScreenQuad`, `DrawScreenQuadEx`, `DrawTextureToScreen`, `DrawTextureToScreenRect`, and `surface`'s draws inside `cam.Start2D`, into the screen or a target of its size | drawn, named | left out, named |

A moved `UpdatePowerOfTwoTexture` answers `render.GetPowerOfTwoTexture()`. `surface`'s draws outside `cam.Start2D`
(`cam.Start3D2D` text and panels in the world) are perspective draws the runtime path traces, since runtime patch 0143
also with a texture of `rtx.uiTextures` bound (`gui/corner8`, `draw.RoundedBox`'s corners), and are left alone here. Reads
and draws into any other target, and everything after the view models, are unchanged. Should a frame have no `PreDrawEffects` with the screen
bound, the window ends at `RenderScreenspaceEffects` or `PreDrawHUD`, before post-processing and the HUD; a read
left over is made at `PostRender`.

The window's steps (`PreRender`, `PreDrawViewModels`, `PreDrawEffects`, `RenderScreenspaceEffects`, `PreDrawHUD`,
`PostRender`, and the four renderables events with their arguments) run first where the render
guard dispatches those events (`NativeLoaderRenderGuard.BeforeEvent`), before every add-on's callback of them, so an
add-on's own `PreDrawEffects` callback finds the window closed whatever the order of the callbacks; the same steps as
hooks are the fallback where a hook library (DLib, ULib) dispatches instead, and each does its work once a frame.

The render guard decides first: what it refuses (an add-on whose screen-space effects it keeps inert, a suppressed
target scope) is passed on to it unchanged, through a tail call so the guard still sees the add-on as the caller; it
answers through `NativeLoaderRenderGuard.WouldRefuse(level)`
([`_nativeloader_guard.lua`](../_nativeloader_guard.lua.md)).

Each call site is named once on the console (the add-on's file and line: frames of Garry's Mod's own `lua/includes/`,
`lua/derma/`, `lua/skins/` and `lua/vgui/` are passed over, so a `draw.RoundedBox` names its caller), for example
`[nativeloader] RTX view models: render.UpdateScreenEffectTexture: read of the screen before the view models made after
them, so they stay path traced (lua/weapons/foo/cl_init.lua:120)`; at most 128 sites.

## The 3D skybox pass and the scene's end (ADR 0431)

- **The 3D skybox pass.** The four renderables hooks (`Pre`/`PostDrawOpaqueRenderables`,
  `Pre`/`PostDrawTranslucentRenderables`) tell it by their third argument, `isDraw3DSkybox`; it comes before the
  world, and lasts until the main view's first such call (`PreRender` and `PreDrawViewModels` end it too). The second
  argument, `bDrawingSkybox`, is true in the main view on maps with a 2D sky and is not read. While it lasts, the 2D
  draws of the table above into the screen (or a target of its size) are left out, `surface`'s draws inside
  `cam.Start3D2D` as well as `cam.Start2D` (the `cam` calls themselves still run), and named once:
  `[nativeloader] RTX scene: surface.DrawRect: 2D draw in the 3D skybox pass left out (there it ended path tracing for
  the whole frame; the main view draws it) (lua/...:line)`. Draws into a smaller target and reads of the screen are as
  above.
- **The scene composited.** At `PreDrawHUD` (GMod's order: `PreDrawEffects`, `RenderScreenspaceEffects`,
  `PostDrawEffects`, `PreDrawHUD`, the HUD), the screen bound, once a frame: the reads still waiting are made, then one
  pixel at the screen's corner is drawn with alpha 1 of 255 inside `cam.Start2D`, which the runtime takes for UI and so
  composites the path-traced image there: every HUD draw after it lies over the image, a 3D HUD drawn with `cam.Start3D` in `HUDPaint` too (patch 0143 would
  otherwise path trace one that came before the frame's first 2D draw). The draw colour and alpha multiplier are put
  back. Not while VR runs (`NLVR`, whose panels draw into their own targets) and never into a render target.

## Settings and commands

| Name | Default | Meaning |
|---|---|---|
| `nativeloader_guard_view_models` | 1 | 0 turns the view model window off (also off while `nativeloader_guard` is 0) |
| `nativeloader_guard_scene_ui` | 1 | 0 turns the 3D skybox rule and the scene's composite off (also off while `nativeloader_guard` is 0) |
| `nativeloader_view_model_pass_status` | | Prints whether each is on, the counts of moved reads, left-out, named and skybox-pass draws and composites, and the named call sites |

`NativeLoaderViewModelPass` (global): `stats`, `sites`, `MAX_QUEUE`, `MAX_SITES`, `Flush()`.

## Tests

[test_view_model_pass.py](../../../../../tools/tests/test_view_model_pass.py.md) runs it in a mocked Garry's Mod
([view_model_pass_harness.lua](../../../../../tools/tests/view_model_pass_harness.lua.md)).
