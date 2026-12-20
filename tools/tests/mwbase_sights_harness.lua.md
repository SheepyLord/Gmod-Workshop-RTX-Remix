# mwbase_sights_harness.lua

Runs the RTX fixes' MW Base patch (`packages/fixes/garrysmod/garrysmod/addons/remixbinary/lua/patcher/addons/cl_mwbase.lua`,
[ADR 0439](../../docs/decisions/0439-mw-base-sights-under-rtx.md)) under LuaJIT with the fixes' own patcher
(`patcher/sh_core.lua` and `patcher/cl_intercepts.lua`, loaded from the folder given) and GMod stood in: convars, hooks,
vectors and the zero angle, the eye at the origin, `render` (the stencil, colour writes, screen reads, render targets, the
view setup), `cam`, `surface`, `mesh`, `CreateMaterial`, `GetRenderTargetEx`, `RemixConfig.SetConfigVariable`,
`util.GetModelMeshes` with hide models as discs at the eyepiece (as MW Base's and MWB Extend Attachment's are), entities,
and `MW_ATTS` as MW Base's loader leaves it (each class with its own copies of what it inherits). MW Base's sights are
stand-ins that draw in MW Base's order, not MW Base's code: an optic's `Render` marks the hide model's outline, draws the
scope cut there, a thermal picture inside it (its background, then the hands, which a scenario has draw MW Base's view
model again, then the bodies' colour where the stencil is above the reference), the hide model with the reticle
(`DoReticleStencil`) and its lens picture into a small render target; a sight's `DoReticleStencil` draws its model into the stencil and then the reticle quad; a
hybrid's `Render` calls the optic's through its class table. The scope's root bone is 12 units ahead of the eye, its
eyepiece on the view's axis.

A frame is the view model pass, then GMod's `PreDrawEffects` with the screen bound, then `PostRender`. Every draw is logged
as path traced until the frame's first read of the screen and as rasterized after it, as the RTX runtime does
([RESEARCH.md](../../docs/RESEARCH.md), R25), with the stencil, colour writes, depth writes, material override and render
target at that moment; meshes with their vertices and texture coordinates; cameras with their target, viewport and field
of view; an entity's bone cache invalidated and its bones set up.

Usage: `luajit mwbase_sights_harness.lua <cl_mwbase.lua> <patcher folder> <scenario>`; prints `PASS <scenario>` or fails
with a Lua error (exit 1). Scenarios: `bug` (`rtx_patcher_mwbase_sights 0`: the scope, the hide model twice and the
reticle quad all path traced, no window, no read), `optic` (the scope traced once; the window traced with the hide
model's 48 vertices, after MW Base's stencil section, 0.1 unit towards the eye, its texture coordinates its place in the
camera's square, the eyepiece's centre at the middle; one camera triangle into the raytraced target with a 508 x 508
viewport, the view's height-wide field of view and 8 units ahead; the target's hash given once; one read; then the
scope's bones invalidated and set up again before the reticle, the hide model's outline marked with the patch's plain
material (no colour, no depth) and its own look drawn, the reticle inside the outline with the view model's field of
view; the hide model and its position as MW Base set them; MW Base's lens picture drawn into its target; a second frame
makes nothing again), `ahead` (the camera past the muzzle, at most 24 and at least 8 units, a point beyond 128 units
left out, 1 unit in front of a wall), `hip` (not looked through: no window, no read), `reticle` (a holographic sight
traced with colour, its outline into the stencil only after the read with the plain material, the reticle inside it, MW
Base's squash applied, no window; an add-on's own `DoReticleStencil` calling its base class's), `thermal` (no 2D into
the screen in the view model pass, the thermal picture after the read inside the outline at MW Base's reference value,
the window), `nested` (the thermal picture's hands draw MW Base's view model, an optic's `Render`, a holographic sight's
and `DoReticleStencil` again: none draws, the bodies' colour keeps the stencil on and its `LESS` test, one reticle;
outside the pass the view model draws), `hybrid` (through the scope a window and the scope's reticle; through the red
dot no window and the hybrid reticle), `no-runtime` (no `RemixConfig`: no window or camera, the reason kept, the rim and
the reticle still drawn), `instances` (an attachment made before the patch wrapped at `OnBuildCustomizedGun`, a copy of
a wrapped class not wrapped twice, a developer reload's new function from the same source and line wrapped), `switch`
(`rtx_patcher_mwbase_sights 0`, `rtx_patcher_mwbase 0`, on again), `frames` (two view model passes in a frame drawn
once, nothing inside a render target's view, nothing left at the frame's end, no read in a frame without sights),
`companion` (`NativeLoaderViewModelPass.Flush` before the read), `blur` (MW Base's view blur does nothing with the
sights on, runs with them off), `error` (MW Base's own message, the hide model and thermal picture put back, nothing
waits), `customization` (drawn without `MW_CUSTOMIZEMENU` while customizing, put back; MW Base's own with the setting
off) and `not-ready` (no `MW_ATTS`: the patch waits, the status command exists).
Reads only the patch and the patcher. Run by
[`test_mwbase_sights.py`](test_mwbase_sights.py.md).
