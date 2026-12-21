# 0442. A lens flare from the sun

- **Status** Accepted 2026-12-20, the user's "Approved, merge and publish". The user's request of 2026-12-20, during
  the work on [ADR 0441](0441-no-starburst-at-the-zenith-in-reflections.md): "Also, please implement lens flare effect
  (can be turned off)."
- **Scope** Runtime patch 0145; the RTX Remix tab's **Lens flare** row (the companion, package only). No loader change.
- **Report** [zenith-starburst-report.md](../handover/zenith-starburst-report.md#the-lens-flare).

## Context

- The runtime had no lens flare. Its post effects run on the upscaled linear HDR image: bloom, motion blur, then
  tonemapping, then the lens effects that work on display values (chromatic aberration, vignette;
  `RtxContext::dispatchPostFxLensEffects`), all under `rtx.postfx.enable`.
- Both RTX skies give the sun to the scene as a distant light (the Enhanced sky's `RtxNumos::updateLights`, the
  Standard sky's own); with a map's own sky the RTX fixes' map lights give the map's sun. The brightest distant light
  is the sun in every case.
- **Whether the sun is in view is in the image.** Geometry, clouds, haze and an eclipse all show in the HDR pixels of
  the sun's disc, and so does the sun's colour as it reaches the camera. A ray test or a cloud lookup would repeat
  what the path tracer already resolved.
- The RTX package's Lua may set the post effects' group (`rtx.postfx.*`, the fixes' Remix option policy), so options
  there need no native change to be switched from the RTX Remix tab.

## Decision

1. **One compute pass after motion blur and before tonemapping** (`fork_lens_flare.comp.slang`, the hook
   `fork_hooks::dispatchLensFlare`): the brightest distant light's direction is projected as a point at infinity with
   the unjittered projection; when it lies in front of the camera within the image, every pixel may get the flare.
2. **Visibility from the image.** Each workgroup reads the light's disc (its half-angle in pixels, at least 1.5) on a
   16 x 16 grid: the share of the samples whose exposed luminance is above `rtx.postfx.lensFlareThreshold` (32) is how
   much of the light is in view, and their mean colour is its colour. Strength is that share times
   `log2(mean / threshold) / 5`, full at 32 times the threshold, faded in over the last 4% of the image toward its
   edge. No pixel within the disc's radius plus 1.5 pixels is written, so every workgroup reads the same, unchanged
   pixels: one dispatch, no storage.
3. **The flare** (`fork_lens_flare_shapes.h`): eight ghosts of a six-bladed aperture along the line from the light
   through the image's centre, one of them only its rim, each 2.5% wider in red and narrower in blue; a faint ring
   0.26 screen heights around the light; six diffraction spikes at right angles to the blades and finer rays of glare.
   It is designed in display brightness and divided by the tonemapper's exposure (`rtx.tonemap.exposureBias` and the
   auto exposure's value, read by option name), so it looks the same at any exposure.
4. **Options**: `rtx.postfx.enableLensFlare` (on), `lensFlareIntensity`, `lensFlareGhosts`, `lensFlareStarburst` (1, 0
   to 4) and `lensFlareThreshold`; it also needs `rtx.postfx.enable`. The Remix menu's post effects show the first four,
   translated into the six languages. The RTX Remix tab's **Lens flare** row (beside Post effects: leave to Remix, On,
   Off) sets `rtx.postfx.enableLensFlare` for the session; like the tab's other Remix rows it is kept by Remix's own
   Save Settings or the tab's Reapply these overrides at every launch ([ADR 0044](0044-remix-settings-persistence.md)).
5. Not drawn in VR (a flare fixed to the eyes) or on a poster's tiles (each tile has its own projection).

## Alternatives

- **Ghosts from the bright parts of the image** (a thresholded, mirrored and blurred copy). Every bright specular
  highlight and lamp flares, the ghosts are blobs rather than aperture shapes, and it costs several passes at a quarter
  of the resolution.
- **A sprite flare with a ray test for occlusion.** The ray misses clouds and haze, and the sprites need a draw path
  of their own.
- **Off by default.** The request asks for a flare that can be turned off.

## Consequences

- With the sun in view the picture has ghosts, a ring and rays that fade with the sun's visibility; with the sun out of
  view, covered or set, the pass returns before writing. Cost: one full-screen dispatch while the sun is on screen,
  most pixels testing eight circles; nothing otherwise.
- Frame generation moves the flare with the scene's motion vectors between frames, as it does any screen-space
  highlight.
- The moon, when it is the brightest distant light at night, flares only when its disc passes the threshold after
  exposure.
