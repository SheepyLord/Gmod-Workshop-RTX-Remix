# 0439. MW Base's sights under RTX: a window to look through, the reticle after the path-traced image

- Status: Accepted 2026-12-20, for GitHub issue 43 ("CROSSHAIR BUG") on the user's word of 2026-12-20 that the
  earlier answer there (the reporter's 6 GB graphics card) was wrong: find the cause and fix it in the RTX package.
  Package only: the RTX fixes' MW Base patch, `patcher/addons/cl_mwbase.lua` (GPL-2.0 like the rest of the fixes part).
- Supersedes the reticle part of that patch as it came from the RTX fixes (reticles hidden outside aiming, a path-traced
  reticle quad 100 units ahead, `rtx_patcher_mwbase_reticle_*`); its customization part stays.
- Report: [issue43-mwbase-report.md](../handover/issue43-mwbase-report.md).

## Context

The reporter: "[MW Base] Modern Warfare 4 Hyeon Burst" (Workshop 3840184975) with "[MW Base] MWB Extend Attachment"
(3322049659), both on Modern Warfare Base (MW Base, 2459720887). Aimed down a 4x scope under RTX, the lens was a flat,
pale green disc: no reticle, no view through it.

How MW Base draws its sights (read in the user's copy of MW Base; behaviour only, no code of it is copied here):

- **A magnified optic** (`att_optic`) is a hole cut with the stencil buffer. Each optic has a "hide" model, a disc at the
  eyepiece, placed at the scope model's root bone. While the scope is looked through, MW Base marks the hide model's
  outline in the stencil, draws the scope model except inside that outline (so the scope's glass and its inside are cut
  away), then draws the hide model with its lens material (an `UnlitGeneric` whose texture MW Base sets to a 512 x 512
  render target, `mw19_rt`, holding the lens's dark rim and a moving parallax shadow it draws in 2D) and the reticle, a
  textured quad 100 units ahead of the scope's `reticle` attachment, only inside the outline. The magnification is the
  whole view's: MW Base narrows the camera's field of view (0.4 times for a 4x), so the hole shows the zoomed world.
- **A red dot or holographic sight** (`att_sight_reticle`) draws its model into the stencil and the reticle quad only where
  the model is.
- **The RTX runtime has no stencil.** Every draw of the frame's view model pass is path traced as geometry (the stencil
  state is recorded and never used: `stencilEnabled` in `rtx_types.h`). So the scope model was path traced whole. MWB
  Extend Attachment's 20 optics have no "lens" bodygroup: their glass is a material of the scope's own mesh
  (`lens/4x_lens`, a `VertexLitGeneric` tinted black by `$color2 0` in Source's shaders), path traced with its raw
  texture, a pale green 1024 x 1024 picture of two lens discs (mean colour 114, 139, 118): the reporter's disc. MW Base's
  own 19 optics do have one, but their front glass is the lens material itself, a render target, which the path tracer
  draws black (ADR 0387). The reticle quad was path traced as an object 100 units ahead (25 after the runtime's view
  model scale), behind the glass, so it never showed. Red dots from MWB Extend Attachment showed no reticle either.
- Reproduced in the PoC (a copy of the public build) with the three add-ons and the Hyeon Burst: under RTX the
  "Cronen Zero-P" 4x showed an opaque lens with the glass's texture and no reticle; without RTX the zoomed world, the
  rim and the reticle.
- **Taking the glass out is not enough.** With the glass left out of the path-traced draw, the lens showed the scope's
  inside, dark: MW Base's stencil cuts the scope's inner tube too, and a material of the scope's body cannot be split.

## Decision

In RTX sessions (`rtx_patcher_mwbase_sights`, default 1, under `rtx_patcher_mwbase`), each sight is drawn in two parts.

1. **While the view models are drawn** (path traced), MW Base's own drawing runs, with two changes:
   - an optic's hide model is a stand-in that passes its placement on and keeps its draws for later, and a thermal
     scope's 2D picture waits; MW Base's call of `DoReticleStencil` with the stand-in marks the optic as looked through;
   - a reticle sight's `DoReticleStencil` runs with its quad draws (`render.DrawQuadEasy`, `DrawQuad`, `DrawSprite`) left
     out, so its model is path traced as MW Base draws it.
2. **A window for an optic looked through.** At that point the hide model's triangles (from `util.GetModelMeshes`, once
   per model) are drawn 0.1 unit in front of it, towards the eye, textured with the ARC9 patch's raytraced render target
   (1016 x 508, descriptor hash `0x9F721457A944740A`, given to the runtime through `RemixConfig` the first time; ADR
   0136). Rays that meet a surface textured with such a target go on from the camera drawn into it. Its camera is one
   empty triangle drawn into the target: the view's angles, a square viewport of the target's height with the view's
   height-wide field of view, from 8 to 24 units ahead of the eye (past the gun's front: its attachment points scaled by
   the runtime's view model scale, 0.25, plus 2). The window's texture coordinates are its place on the screen in that
   square, so a ray through the window goes on as the view's own ray from past the gun: the hole shows the path-traced,
   zoomed world, past the scope's glass and inside. The rest of the scope stays path traced. A wall nearer than the
   camera's distance along the view keeps the camera 1 unit in front of it.
3. **After the view models** (GMod's `PreDrawEffects`, the screen bound): the companion's view-model window is closed
   (`NativeLoaderViewModelPass.Flush`, ADR 0385), the screen is read once (`render.UpdateScreenEffectTexture`), which ends
   path tracing there and puts the image on the screen, and MW Base's own `DoReticleStencil` draws what waited, with the
   view model's camera (`render.GetViewSetup()`'s `fovviewmodel` and its near and far planes) and the stencil, over the
   image, as without RTX: an optic's hide model with the rim and shadow and the reticle inside its outline (a thermal
   scope's picture first, inside the outline at MW Base's reference value); a reticle sight's reticle where its model
   is. One entry an attachment a frame; nothing inside a render target's view; what is left is dropped at `PostRender`.
   Three things make that pass draw as MW Base's own does inside the view model pass:
   - **The scope's bones are built again first** (`InvalidateBoneCache`, `SetupBones`). MW Base places the reticle at
     the scope's reticle point plus 100 units along it, and that point (`mw_utils.GetFastAttachment`) is updated by
     each bone build of the scope; at `PreDrawEffects` the last build was not the view model pass's: in the PoC the
     reticle would have been drawn 92 units behind the eye, facing back, and no optic showed one.
   - **MW Base's view model drawn again inside that pass draws nothing**: the thermal picture draws the hands and the
     players at blend 0, which in the PoC ran the view model's optic `Render` and a sight's `DoReticleStencil` again;
     each ends by turning the stencil off, so the thermal picture's colour for bodies covered the whole screen (a white
     veil). The view model's `Draw`, an optic's `Render` and a `DoReticleStencil` other than the patch's own call return
     at once while the pass runs.
   - **Outlines are marked with a plain material** (`color/white`, `$ignorez`) with colour and depth writes off, then
     the model's own look is drawn where MW Base draws it (the hide model's rim and shadow; a reticle sight's look is
     the path tracer's), so the outline depends neither on a model's textures nor on what the depth buffer holds after
     the path-traced image.
4. MW Base's view blur (`mgbase_fx_blur`, off by default: a screen read and 2D draws inside the view model) does nothing
   while this is on.
5. The patch wraps MW Base's two functions where MW Base copied them: every attachment class and every attachment on a gun
   whose `Render` is `att_optic`'s or whose `DoReticleStencil` is `att_sight_reticle`'s (by identity, or by source file
   and line after a developer reload), at the patch's start and at each `OnBuildCustomizedGun`; an add-on's own function
   that calls its base class's reaches the wrapped one. `rtx_patcher_mwbase_status` prints the counts and the window's
   state. Without `RemixConfig` or the target, there is no window (the glass shows, as before) and the rim and reticle
   are still drawn after the image.

Rejected:

- Leaving the scope's glass out of the path-traced draw (materials inside the hide model's outline, found from the
  meshes): the scope's inside then blocks the view (measured: a dark lens).
- Drawing the whole scope in raster after the image, as MW Base does without RTX: its body would be the only unlit part
  of the gun.
- A cut of the scope's mesh for the path tracer (a copy without the triangles inside the outline): fragile with bones,
  bodygroups, skins and materials of each add-on's models. The runtime's user clip plane (one a draw) cannot cut a hole.
- A path-traced reticle (the former patch): the quad behind the glass, lit by the scene, and visible outside the lens
  without the stencil.

## Consequences

- Aiming down an MW Base optic under RTX shows the zoomed, path-traced world through the lens with the reticle and the
  lens's rim, as without RTX; a thermal scope shows its thermal picture; red dots and holographic sights show their
  reticle. Measured in the PoC: see the report.
- While an MW Base sight is drawn, path tracing ends after the view models: one screen copy a frame (as ARC9's patch
  does), and what is drawn after the view models in those frames (effects, the HUD) is rasterized, as it already is.
- The scope's camera is past the gun's front: what is closer to the eye than 8 to 24 units is not seen through the
  scope. Rays through the window carry the runtime's approximation of motion vectors, so the picture may smear under
  DLSS while panning (as ARC9's scopes).
- The runtime keeps one render-to-texture camera a frame, the first drawn; an MW Base and an ARC9 scope share the target
  and are never drawn in one frame.
- The reticle is drawn without the path-traced depth: hands passing in front of a sight do not hide it.
- The target's hash joins the runtime's user layer at the first scope looked through, as ARC9's does (ADR 0136): saving
  the Remix menu's settings writes it to `user.conf`; the package never writes that file.
- MW Base's add-ons that draw their own sight in another way are not covered (MWB Extend Attachment's APEX PIP renders a
  second view into a screen-sized target in `Think`; not checked).
- The scope's bones are built once more a frame while an optic is looked through (a model of the gun's attachments).
- Tests: `tools/tests/test_mwbase_sights.py` with `mwbase_sights_harness.lua`; the PoC runs in the report.
