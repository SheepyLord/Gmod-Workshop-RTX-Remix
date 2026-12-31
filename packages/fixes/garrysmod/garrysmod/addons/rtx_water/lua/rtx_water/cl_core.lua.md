# cl_core.lua

Client lifecycle and material management for RTX Water. The water add-on supplies its modules,
settings and map surface information. It saves the original textures and flags, assigns water
categories, starts the native or Lua surface and restores the originals on stop. Switching to
Source releases the traced material bindings, categories and options. The camera sees the map's
own water and the current interaction effects. The same planes, wave field, objects and marks
survive. Refreshes keep the engine materials until path tracing resumes. Turning water off or
unloading the map still stops the simulation. The recovery record is `data/rtx_water/originals.json`.
Use `rtx_water_status` in the game to inspect it. No process exit code.

Lake uses its own scattering of 0.17 per metre and the transmission colour in `cl_data.lua`.
Custom appearance uses 0.08 per metre with the selected colour, clarity and IOR while native water
is active. The fallback material uses the chosen water type and its scattering. This leaves archived
custom controls available for the next native start.

## While Source draws

- **Views.** The game calls the draw hook for the cameras of its water before it does for the view itself.
  With the eye over water that reflects entities these are the mirror (`_rt_WaterReflection`), whose
  `EyePos()` lies as far below the surface as the player's eye is above it, and the refraction
  (`_rt_WaterRefraction`). With the eye under water it is what lies over the surface, seen with the player's
  own eye and drawn straight to the screen: two views without a render target. (Right at the surface there
  are two as well.) So what goes by the player's eye once a frame is done in the first view without a
  target: the bodies, the core's update and flush, the question whether the view is under water. The mirror
  is drawn the spray, the mist and the marks, the refraction the bubbles and blood, a view to the screen all
  of them. If another add-on draws the whole picture into a target of its own, its first view counts. RTX
  keeps the order it had: the first view of a frame.
  Known limit: what one sees through a pane of `func_reflective_glass` goes into the refraction's target too,
  so RTX Water's spray, mist and marks are not to be seen behind it.
- **The engine's effects.** None of them is hidden. `effects/splash2` is the picture of every shot's splash,
  also of those nobody tells RTX Water of, and of the sandbox's emitter and other add-ons. `cl_white.lua`
  leaves out RTX Water's own spray where the game throws one.
- **A start in Source.** RTX Water starts two seconds after the map and leaves the map's water alone
  if the switch reports or has been asked for Source (`NativeLoaderRasterActive`, the first two answers of
  `NativeLoaderRenderer.status()`). If that request is taken back without an event, the next picture is RTX's.
- **The way back.** The switch raises `NativeLoaderRendererChanged` a fifth of a second before it asks for
  tracing. What a rasterised picture does not show is made ready at once: categories, options and the core's
  fine meshes. The map's water stays until the first `PreRender` after the request, which comes before
  anything of the first picture that can be traced. An older switch without `status()` gets RTX's water at once.
- **Other add-ons.** `RTXWater_StateChanged(now, before)` runs with `now` nil when Source takes
  over, as when RTX Water stops, and with the settings when RTX is back. `RTXWater.IsCalm()` is true
  while Source draws. `RTXWater.GetState()` keeps answering what is set.
- **Foam** ([ADR 0712](../../../../../../../../docs/decisions/0712-foam-is-set-by-one-choice-or-in-detail.md)). With the other options of a map with water the
  renderer gets how long foam lasts (`FOAM_SECONDS` by the kind of water, times `rtx_water_foam_time`) and how lively the
  water laps at its shores (`W.LAPPING` by the wave pattern, times the wave strength; a map's profile may say `lapping`, 0 to 1).
  Both are put back when the map ends. The other numbers of the foam are in `cl_options.lua` (`W.FOAM`, `rtx_water_wind`), and the
  choice that sets several of them in `cl_menu.lua` (`W.FOAMS`).
