# 0431. UI drawn in the 3D scene no longer ends path tracing

- **Status** Accepted 2026-12-20, from the user's report of the same day ("In the active game session, the RTX render
  is wrong, please find out the cause") and their request once the cause was found: "Extend the guard to avoid similar
  situations which broke RTX [...] this is a path other addons might take to broke the entire RTX rendering."
- **Scope** Runtime patch 0143 (`rtx.uiTexturesScreenSpaceOnly`); the companion's
  `lua/autorun/client/nativeloader_view_model_pass.lua` (the 3D skybox pass, the scene composited once it is drawn);
  one line of the render guard's dispatcher (`lua/autorun/_nativeloader_guard.lua`: a step it runs before an event's
  callbacks gets the event's arguments); tests. The Advanced MMD Animation Player's own tags moved to the screen in a
  decision of their own.
- **Relates to** [ADR 0385](0385-path-tracing-through-the-view-models.md) (screen reads made after the view models, 2D
  inside them left out), whose window this extends, and [ADR 0279](0279-omit-unsupported-draws-and-protect-the-rtx-sky.md)
  (draws the renderer cannot run, add-ons' sky callbacks under the RTX sky).

## Context

The user's game on their OMV Dijiang remaster, its own sky with its 3D skybox shown: a white void where the walls and the
sky were, the character flat and washed out, while the Advanced MMD Animation Player had an NPC assigned to a dance.
The player draws an assigned actor's tag from `PostDrawTranslucentRenderables` with `cam.Start3D2D`, `draw.RoundedBox`
and `draw.SimpleText`. Live A/Bs in that game (the hook swapped for eight seconds, a screenshot three seconds in, the
same function put back): without the tag in the 3D skybox pass the world was path traced again and the view model
still flat; without it in every pass all of it was path traced (the toolgun's screen read 29 fps against 10).

- **What ends path tracing for a frame** ([RESEARCH](../RESEARCH.md), R25): `D3D9Rtx::makeDrawCallType` answers
  "rasterized, inject RTX" for the first draw `isRenderingUI()` takes for UI, and every later draw of the frame is
  rasterized over the path-traced image. `isRenderingUI` takes a fixed-function draw with an orthographic projection
  and depth writes off, **or any draw with a texture of `rtx.uiTextures` bound**, whatever its projection.
- **GMod's own 2D textures are on that list.** The package's classic defaults list 18 hashes; `gui/corner8`
  (`0x6B418C05126CC199`), the corner `draw.RoundedBox` uses up to a radius of 8, is one, with
  `icon16/bullet_arrow_down.png` and `games/16/garrysmod.png`. A rounded box in `cam.Start3D2D` is a perspective draw
  in the world; its corners made it UI anyway. Its text and rectangle (`vgui/white`, not on the list) were already path
  traced as world surfaces.
- **The 3D skybox pass comes before the world.** GMod calls the four renderables hooks there with `isDraw3DSkybox`
  (their third argument) true; an add-on that does not check it draws its tags there too, and the first UI draw of
  that pass made the whole frame the rasterized picture. In the user's game the tag hook ran twice a frame,
  `(false, true, true)` in the skybox pass and `(false, false, false)` in the main view.
- The same path is open to any add-on: name tags and labels from render hooks, an entity's 3D2D screen with rounded
  boxes in its `Draw`, Derma panels painted in 3D2D, and, in the screen's 2D, overlays drawn from a 3D hook.

## Decision

1. **Runtime patch 0143, `rtx.uiTexturesScreenSpaceOnly` (default True).** A draw whose projection is a perspective one
   (`_44 == 0`, `_34 != 0` in D3D's row-vector layout) is in the world: a UI texture no longer makes it UI, and it is
   path traced with the scene like the text and rectangles of the same 3D2D block. Screen-space UI (an orthographic or
   untransformed projection, `_44 == 1`) is tested as before, and the orthographic fixed-function rule is unchanged.
2. **The 3D skybox pass (the companion).** While the renderables hooks run with `isDraw3DSkybox` true, and until the
   main view's first one, an add-on's 2D drawing into the screen (or a target of its size) is left out: `surface`'s
   draws inside `cam.Start2D` or `cam.Start3D2D`, `render.DrawScreenQuad`, `DrawScreenQuadEx`, `DrawTextureToScreen`
   and `DrawTextureToScreenRect`; the `cam` calls themselves still run. Each call site is named once on the console
   (`[nativeloader] RTX scene: ...`). The pass is told by the third argument only: the second, `bDrawingSkybox`, is true
   in the main view on maps with a 2D sky. Reads of the screen there are moved after the view models as before.
3. **The scene composited once it is drawn.** At `PreDrawHUD`, the screen bound, once a frame, the companion draws one
   pixel at the screen's corner with alpha 1 of 255 inside `cam.Start2D`: a fixed-function draw with an orthographic
   projection and depth writes off, which the runtime takes for UI. GMod's order, measured in a copy of the public
   build: `PreDrawEffects`, `RenderScreenspaceEffects`, `PostDrawEffects`, `PreDrawHUD`, `HUDPaintBackground`,
   `HUDPaint`, so the effects of both effect hooks are drawn before it, and every HUD draw after it lies over the
   path-traced image (post-processing that reads the screen composites it there itself, as before). Without it, point 1 would path trace a 3D
   HUD (`cam.Start3D` in `HUDPaint`) that came before the frame's first 2D draw into the world instead of drawing it
   over the image. Moved reads are made first; the draw colour and alpha multiplier are put back; nothing while VR
   runs (`NLVR`), which draws its panels into their own targets.
4. **The render guard's dispatcher hands its steps the event's arguments** (`pcall(before, ...)`), so the renderables
   steps run before every add-on's callback knowing the pass. Where a hook library (DLib, ULib) dispatches, the same
   steps run as ordinary hooks, as in ADR 0385.
5. `nativeloader_guard_scene_ui 0` turns 2 and 3 off, `nativeloader_guard 0` everything; 1 stays a runtime option a
   player can set to False in the game root's `rtx.conf`.

## Consequences

- Labels, name tags and 3D2D screens with rounded boxes or listed icons stay in the path-traced picture: lit by the
  scene and hidden behind what stands in front of them, also where the add-on asked `cam.IgnoreZ`, as its text already
  was.
- Add-ons' 2D drawn in the 3D skybox pass is gone; the main view still draws it.
- 2D into the screen before the view models (orthographic) still ends path tracing there and is named, as in ADR 0385.
- The image is composited at a fixed point after the 3D scene: effects drawn in `PreDrawEffects` and `PostDrawEffects`
  are still path traced, post-processing and the HUD are drawn over the image as before, and a 3D HUD is too.
- **Labels in the world look plain under RTX.** Path traced, a label's box takes the vertex colour the runtime
  normalises as baked lighting (`rtx.vertexColorIsBakedLighting`: each colour divided by its largest component, so a
  dark box turns pale) and its small text is lost against it: a pale panel. Text drawn without a rounded box has always
  been path traced this way; now boxed labels are too, instead of ending path tracing. Drawing them over the picture
  instead would show them through walls: the runtime does not rasterize what it path traces
  (`preserveOriginalDraw` is false for fixed-function draws), so the game's depth buffer holds no world to test
  against. The Advanced MMD Animation Player's tags are drawn on the screen instead (their own decision).
- A frame without a map (the main menu) or that never reaches those hooks with the screen bound is unchanged.
