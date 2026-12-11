# 0385. Path tracing through the view models: screen reads made after them, 2D inside them left out

- Status: Accepted 2026-12-10, the user's QoL report of the same day (items 7 and 9 of the round). Extends ADR 0136's
  point 5 (ARC9's own screen reads moved after the view models) to every add-on. Package only: the companion's
  `lua/autorun/client/nativeloader_view_model_pass.lua`, and `state.WouldRefuse` in the render guard
  (`lua/autorun/_nativeloader_guard.lua`).
- Report: [qol-2026-12-10-report.md](../handover/qol-2026-12-10-report.md).

## Context

The user, in their game (the public branch, 3840 x 2160): the first-person ARC9 MP5 "has layering issue", with "a lot
of other weapon, HUD or prop models from other addons" showing the same; and the AUG's 2.75x scope black when aimed.
Their screenshots: the MP5's suppressor drawn in front of the front sight with its rear end and bore toward the eye,
oversized chrome rail clamps over the receiver; the AUG's lens black with a small green dot.

- The RTX runtime path traces a frame up to its first 2D draw into the screen (or a target of its size) or its first
  read of the screen, injects the image there and rasterizes every later draw ([RESEARCH](../RESEARCH.md), R25). ARC9's
  own reads before its gun were moved after the view models in R25 (ADR 0136); nothing kept any other Lua from doing it.
- **Reproduced in a copy of the public build 27128702** with ARC9 and Gunsmith Reloaded, the user's MP5 loadout, the
  Desert Tan camo and the clock charm, and a probe that reads the screen at a chosen point:
  - read in `PreDrawViewModels` (before the view models): the AUG's lens black with the green dot, the scope body flat,
    the MP5 unlit with bright chrome clamps, as in the user's screenshots; without the read the lens shows the
    magnified, path-traced view;
  - read at the start of ARC9's `ViewModelDrawn` (after the gun's own model, before its attachments): the user's MP5
    exactly, the suppressor in front of the front sight showing its bore, the clamps large over the receiver. The gun's
    body is path traced with the runtime's view-model handling (scaled towards the eye), its attachments are rasterized
    afterwards where the game projects them, with nothing between them in depth.
- What did it in the user's session is not known. In the copy, with ARC9 alone and with all 858 of the user's Workshop
  subscriptions mounted, no screen read or 2D draw came before or inside the view models over thousands of frames
  (empty hands, the MP5, the AUG aimed). The user's game also has loose add-ons and a scene this test did not have.

## Decision

In RTX starts, from a frame's `PreRender` until its view models are drawn (`PreDrawEffects` with the screen bound, at the
latest `RenderScreenspaceEffects` or `PreDrawHUD`):

1. **A read of the screen is made after the view models instead**, in the order asked: `render.UpdateScreenEffectTexture`,
   `UpdateRefractTexture`, `UpdatePowerOfTwoTexture`, `UpdateFullScreenDepthTexture` and `CopyRenderTargetToTexture`
   while the screen is bound. The add-on's texture then holds the frame up to the view models, a step later than it
   asked (under RTX the screen holds no path-traced image before injection anyway).
2. **While the view models are drawn** (from `PreDrawViewModels`), a 2D draw into the screen or a target of its size
   (`render.DrawScreenQuad`, `DrawScreenQuadEx`, `DrawTextureToScreen`, `DrawTextureToScreenRect`, `surface`'s draws
   inside `cam.Start2D`) is left out: there 2D belongs in a render target, and on the screen it splits a gun from its
   attachments. **Before the view models** such a draw is kept (it may be an add-on's effect over the world) and named.
3. The render guard decides first: what it refuses goes on to it unchanged with the add-on as its caller (a tail call;
   `NativeLoaderRenderGuard.WouldRefuse`), so its inert-effect policy (ADR 0086) is not bypassed by the move.
4. Each call site is named once on the console with its file and line; `nativeloader_view_model_pass_status` lists
   them. `nativeloader_guard_view_models 0` turns it off.
5. The window opens and closes first where the render guard dispatches the events (`PreRender`,
   `PreDrawViewModels`, `PreDrawEffects`, `RenderScreenspaceEffects`, `PreDrawHUD`, `PostRender`): its dispatcher runs
   `NativeLoaderRenderGuard.BeforeEvent`
   before every callback, so an add-on's own `PreDrawEffects` callback (the RTX fixes' ARC9 patch ends path tracing
   there on purpose, then draws ARC9's holosights and lens flares) is never taken for one inside the view models,
   whatever the order of the callbacks. Where a hook library (DLib, ULib) dispatches instead, the same steps run as
   ordinary hooks.

## Consequences

- A weapon base or add-on that reads the screen before its gun (as ARC9 did) no longer costs the gun its path tracing
  or a magnified scope its picture; a 2D draw between a gun and its attachments no longer lays them over the gun.
- 2D before the view models still ends path tracing there; the console line names the add-on for a report.
- Effects that composite the screen before the view models (blurs, outlines) see it a step later or lose a draw inside
  the view model pass; under RTX those effects were already inert or broke the picture.
- A weapon base that draws a scope overlay in 2D inside its view model callbacks loses it under RTX while this is on
  (`nativeloader_guard_view_models 0` brings it back, without the gun's path tracing). In the user's subscriptions only
  ARC9's `PreDrawViewModel` draws 2D there (its customization background, already left out by its patch), by a static
  read of the 808 items on 2026-12-10.
- Reads into render targets, views into targets and everything after the view models are unchanged.
