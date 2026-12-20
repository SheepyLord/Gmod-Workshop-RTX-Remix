# test_mwbase_sights.py

[ADR 0439](../../docs/decisions/0439-mw-base-sights-under-rtx.md) (GitHub issue 43): unit tests of the RTX fixes' MW Base
patch as the package ships it (`packages/fixes/garrysmod/garrysmod/addons/remixbinary/lua/patcher/addons/cl_mwbase.lua`).
`MWBaseSightsTests` runs [`mwbase_sights_harness.lua`](mwbase_sights_harness.lua.md) under LuaJIT, one scenario per test
(skipped without LuaJIT), with the fixes' own patcher (`patcher/sh_core.lua`, `patcher/cl_intercepts.lua`): the fault itself
with the sights switch off (an aimed optic's scope, hide model and reticle quad all reach the path tracer, no window,
nothing is drawn after the image); an aimed optic (the scope traced, a window of the hide model's triangles traced just in
front of it with its place on the screen as texture coordinates, its camera as one empty triangle in the raytraced render
target with the view's angles and height-wide field of view, the target's hash given to the runtime once, no hide model
or reticle for the path tracer, one screen read after the view models, then the scope's bones built again and the hide
model and the reticle inside its outline with the view model's camera); the window's camera past the gun's front; an optic at the hip (MW Base's drawing,
no read); a red dot or holographic sight (its model traced, its outline drawn into the stencil only and its reticle after
the image; an add-on's own `DoReticleStencil` that calls its base class's); a thermal scope (its 2D picture after the
image inside the outline); MW Base's view model drawn again from inside the thermal picture (nothing drawn, the stencil
left on for the bodies' colour); a hybrid through its scope and through its red dot; a runtime without `RemixConfig` (no
window, the rim and reticle still drawn); attachments made before the patch and after a developer reload wrapped once; the
two settings; one draw a frame and none inside a render target's view; the companion's view-model window closed before
the read; MW Base's view blur; MW Base's errors passed on with everything put back; the customization view; and the patch
waiting while MW Base is missing.

Usage: `python -I -m unittest discover -s tools\tests -p test_mwbase_sights.py` (or the whole suite through
`tools\test.ps1`). No side effects; exit status is unittest's.
