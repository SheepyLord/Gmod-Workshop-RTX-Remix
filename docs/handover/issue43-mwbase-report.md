# MW Base's scopes under RTX: a window to look through, the reticle after the image (GitHub issue 43, 2026-12-20)

Claude (a subagent of the coordinating session), on the branch `mwbase-scopes`. Decision:
[ADR 0439](../decisions/0439-mw-base-sights-under-rtx.md). Package only: the RTX fixes' MW Base patch,
`packages/fixes/garrysmod/garrysmod/addons/remixbinary/lua/patcher/addons/cl_mwbase.lua` (GPL-2.0, the fixes part's
licence) and its in-package test `patcher/tests/cl_mwbase_dependency_tests.lua`. No loader, runtime, render guard or
companion change.

## The brief

GitHub issue 43, "CROSSHAIR BUG": with "[MW Base] Modern Warfare 4 Hyeon Burst" (Workshop 3840184975) and
"[MW Base] MWB Extend Attachment" (3322049659) on Modern Warfare Base (MW Base, 2459720887), aiming down a scope under
RTX shows the lens as a flat, green-tinted disc: no reticle and no magnified picture. The earlier answers on the issue
(the reporter's 6 GB laptop graphics card) were wrong (the user, 2026-12-20): find the real cause and fix it in the RTX
package. The user allowed downloading the two items anonymously with steamcmd into `out` for the PoC copy only.

## The cause

MW Base draws every sight with the stencil buffer, and the path tracer has none.

- **A magnified optic is a hole in the scope.** MW Base marks the outline of the optic's "hide" model (a disc at the
  eyepiece) in the stencil, draws the scope model except inside it (its glass and its inside cut away), draws the hide
  model with a lens picture of its own (the dark rim and a moving parallax shadow, drawn in 2D into a 512 x 512 render
  target, `mw19_rt`) and draws the reticle, a quad 100 units ahead of the scope, only inside the outline. The zoom is
  the whole view's (MW Base narrows the camera's field of view), so the hole shows the magnified world.
- **A red dot's or holographic sight's reticle** is a quad drawn only where the sight's own model is.
- **Under RTX** every draw of the view model pass is path traced as geometry; the stencil state is recorded and never
  used. MWB Extend Attachment's 20 optics keep their glass in the scope's own mesh (no lens bodygroup), the material
  `lens/4x_lens`, which Source's shaders tint black (`$color2 [0 0 0]`) and the path tracer draws with its raw texture,
  a pale green picture of two lens discs (mean RGB 114, 139, 118): the reporter's disc. MW Base's own 19 optics have a
  lens bodygroup, but their front glass is the lens material itself, a render target, which the path tracer draws black
  ([ADR 0387](../decisions/0387-arc9-camos-detail-kept-off-under-rtx.md)). The reticle quad is path traced as an object
  100 units ahead (25 after the runtime's view model scale), behind the glass. MWB Extend Attachment's red dots and
  holographic sights lost their reticle the same way.
- The graphics card's memory plays no part: the same happens on every card.
- Two more things kept the first versions of the fix from showing what MW Base shows, both found in the PoC: MW Base
  places the reticle at the scope's reticle point, which only a bone build of the scope updates, and after the view
  models that point was 92 units behind the eye, facing back; and MW Base's thermal picture draws the hands and the
  players, which, outside MW Base's own view model pass, draws the view model again with its optic and sights, whose
  stencil sections turn the stencil off under the thermal picture (a white veil over the whole screen).

## The fix

ADR 0439 has the design; in short, in RTX sessions (`rtx_patcher_mwbase_sights`, default 1):

1. While the view models are drawn, MW Base's own drawing runs with the hide model replaced by a stand-in whose draws
   wait (its placement passes on to the real one), a thermal scope's 2D picture waiting too, and a reticle sight's
   quad draws left out; so the path tracer gets the scope and a sight's model as MW Base draws them.
2. When MW Base calls `DoReticleStencil` with the stand-in (the optic is looked through), the patch draws a **window**:
   the hide model's triangles (read once per model with `util.GetModelMeshes`), 0.1 unit towards the eye, textured
   with the ARC9 patch's raytraced render target (ADR 0136). Its camera, one empty triangle drawn into the target, has
   the view's angles and the view's height-wide field of view and starts 8 to 24 units ahead of the eye, past the gun's
   front (and in front of a wall closer than that). The window's texture coordinates are its place on the screen in the
   camera's square, so a ray through it goes on as the view's own ray: the path tracer shows the zoomed world through
   the lens, past the scope's glass and inside.
3. Once the view models are drawn (GMod's `PreDrawEffects`, the screen bound), the companion's view-model window is
   closed (`NativeLoaderViewModelPass.Flush`, [ADR 0385](../decisions/0385-path-tracing-through-the-view-models.md)), the
   screen is read once, which ends path tracing there, and MW Base's own `DoReticleStencil` draws what waited over the
   image with the view model's camera and the stencil: the lens's rim and shadow and the reticle inside the outline, a
   thermal scope's picture first, a reticle sight's reticle where its model is. The outlines are marked with a plain
   material (no colour, depth test or depth write) before the model's own look. Before that the scope's bones are built
   again (`InvalidateBoneCache`, `SetupBones`), so MW Base's reticle point is this frame's, and while the pass runs MW
   Base's view model drawn again from inside it (the thermal picture's hands) draws nothing: its `Draw`, an optic's
   `Render` and any `DoReticleStencil` but the patch's own call return at once.
4. MW Base's view blur (`mgbase_fx_blur`, off by default), a screen read and 2D inside the view model, does nothing.
5. The customization part of the patch, from the RTX fixes, is unchanged. Its path-traced reticle
   (`rtx_patcher_mwbase_reticle_*`) is gone.

## Tests

- `tools/tests/test_mwbase_sights.py` runs `tools/tests/mwbase_sights_harness.lua` under LuaJIT with the fixes' own
  patcher and MW Base stand-ins that draw in MW Base's order; 17 scenarios (the fault with the switch off, an optic with
  its window, camera, read, bone rebuild, outline and reticle, the camera's distance and a wall, at the hip, a
  holographic sight and an add-on's own `DoReticleStencil`, a thermal scope, MW Base's view model drawn again inside the
  thermal picture, a hybrid both ways, no `RemixConfig`, attachments made before the patch and after a developer
  reload, the switches, frames and render targets, the companion's flush, the blur, MW Base's errors, the
  customization view, MW Base missing), 17 passing against the packaged file. Removing the bone rebuild fails `optic`;
  removing any of the three nested-draw guards fails `nested`.
- The in-package test `patcher/tests/cl_mwbase_dependency_tests.lua`, updated for the wrapped classes, passes under
  LuaJIT with the patcher (a scratch runner maps `include`).
- `tools\test.ps1 -SkipNative`: see the end of this report.

## PoC runs

All in the PoC (public build), loader 1.1.0, the published RTX package `0.0.0-dev.20261220031212+904542b9` with the
branch's patch as a development add-on over it where marked, MW Base and the two Workshop items as extracted folders,
gm_construct, 1920 x 1080, `mgbase_sv_breathing 0`, a probe that puts each sight on the Hyeon Burst, aims, and takes
a screenshot per mode. Evidence under `out/worktrees/mwb/out/iss43/runs/` (scratch, not tracked).

| Run | What ran | What it showed |
|---|---|---|
| r1 | Published package; a first fix that left the scope's glass out of the path-traced draw; RTX off | Published: aimed (the screenshots covered by the companion's guide window, opened in a fresh data folder; the driver writes `guide_shown.txt` since). The glass left out: the lens dark (20, 25, 29 at the centre against 38, 61, 68), the scope's inner tube in the way, no reticle. RTX off: every sight as MW Base intends (`render.Capture` pictures) |
| r2 | Published package; the window | Published: Extend's 4x scopes a green-grey disc, MW Base's 4x a black lens, no reticle, Extend's holographic sight no reticle. The window: the zoomed, path-traced world through every optic, aligned with the view outside, the rim drawn; no reticle in any optic; the thermal scope's picture under a white veil over the screen; red dot and holographic reticles drawn |
| r3 | (stopped) | The driver was stopped by mistake after it had taken the lock and moved the PoC's folders aside: rolled back with `vr_session.restore` (verified clean, the field snapshot's rollback clean), the lock released, the run repeated as r4 |
| r4 | Outlines with the plain material; a stencil test after the read; a trace of the thermal picture's stencil calls; RTX off with the thermal scope | Still no reticle in optics. The stencil works after the read (clear to 0, tests applied to `surface` draws) but is off after the hands and players are drawn at blend 0; the trace shows MW Base's optic `Render` and `DoReticleStencil` running inside the thermal picture. RTX off: the thermal scope's dark picture with noise |
| r5 | The scope's bones built again; nested view model draws blocked; the same without the bone build; the outline shown | Every sight as without RTX; without the bone build no reticle; the outline exactly the lens. The reticle point before the build 92 units behind the eye facing back, after it 108 ahead |
| r6 | The packaged file's exact bytes, nine sights, the switch on and off | All nine sights right with the switch on; per frame one window, one read and one deferred draw (a red dot or holographic sight: one reticle, one read), none with it off; the PoC restored clean |

Every run held `out/r10/poc.lock`, restored the PoC (`restoration clean: True`), kept `user.conf` unchanged and put
`cfg/client.vdf`, `cfg/server.vdf` and the registry's video settings back.

Screenshots (scratch, under `out/worktrees/mwb/out/iss43/`, not tracked):

- Before, after and without RTX side by side, one sheet a sight: `png/compare-01-mw2_fourx_05.png` (the issue's
  Cronen Zero-P 4x), `compare-02-bo6_scope_of02.png`, `compare-03-mw2_hybrid_06_pro.png`,
  `compare-04-att_vm_4x_west01.png` (MW Base's own 4x, black before), `compare-05-mw2_scope_ft02.png` (the thermal
  scope; "before" is the switch off), `compare-06-mw2_holo_01.png`, `compare-07-att_vm_minireddot01.png`; all of them
  in `png/compare-all.png`.
- The full frames: before `runs/r2/poc/base/shot-01-mw2_fourx_05-ads-pub.png`, after
  `runs/r6/poc/final/shot-01-mw2_fourx_05-ads-on.png`, without RTX `runs/r1/poc/nortx/captures/mw2_fourx_05-ads-pub.jpg`;
  the other sights in the same folders (`runs/r6/poc/final/shot-*-ads-on.png` and `-ads-off.png`, `-hip.png`).
- The diagnostics: `runs/r4/poc/fix3/shot-02-mw2_fourx_05-ads-st.png` (the stencil test's rectangles; its lens black
  because the test's own draws of the hands ran the view model again after the read), `runs/r5/poc/fix5/shot-02-mw2_fourx_05-ads-nb.png`
  (no bone build, no reticle) and `shot-03-mw2_fourx_05-ads-ol.png` (the outline in magenta), and `png/r4-thermal.png` (the veil).

## Not tested

- Only the Hyeon Burst and nine sights: six of MWB Extend Attachment's (the Cronen Zero-P, Dobrych 4x and FORGE TAC
  DEL TA 4 scopes, the SZ BULLSEYE Oscar-9 hybrid, the Schlager Thermal View and the CORIO ENFORCER holographic sight)
  and three of MW Base's (the Scout Combat Optic, the Corp Combat Holo Sight and the G.I. Mini Reflex), on gm_construct,
  single player, 1920 x 1080, one GPU (the PoC's NVIDIA card). The reporter's 6 GB laptop GPU and other resolutions were not tried; nothing in the
  fix depends on the card or the resolution (the window's texture coordinates use the screen's size).
- Other MW Base weapons and the other optics of both add-ons were not looked through one by one; they share the two
  functions the patch wraps. An add-on optic whose `DoReticleStencil` does not call MW Base's gets no window and no
  deferred reticle (its hide model stays undrawn), roughly as before the fix.
- MWB Extend Attachment's APEX PIP holographic sight renders a second view into a screen-sized target in `Think`;
  not checked.
- Hands or a muzzle flash in front of an aimed sight: the reticle and rim are drawn over the path-traced image, their
  outline without a depth test, so a hand in front of a sight would not hide its reticle; not seen in the runs (the
  sights were aimed still).
- Multiplayer, ARC9 and MW Base in one session, and DLSS frame generation were not tried. The window shares ARC9's
  raytraced target and camera; only one of them is aimed at a time.
- `mgbase_fx_blur 1` (off by default): the blur does nothing while the patch's sights are on; not looked at in a game.
- The non-RTX check ran with the published package's Lua stood down (RTX off), as every RTX-off start does; the patch
  is part of the RTX fixes, which do not run without RTX.

## For the lead's guard work

- This patch reads the screen once a frame in `PreDrawEffects` while an MW Base sight is aimed, after calling
  `NativeLoaderViewModelPass.Flush()` (ADR 0385). If the guard work moves or changes that window, this read must still
  come after the view models, and the flush must stay public.
- MW Base draws its lens picture in 2D into `mw19_rt` (512 x 512) inside the view model pass; the view-model-pass
  guard lets 2D into a render target that is not screen-sized through, and the patch relies on that. MW Base's view
  blur (`mgbase_fx_blur`), a screen read and full-screen 2D inside the view model, is made inert by the patch.
- The patch draws into the ARC9 patch's raytraced render target (`nativeloader_arc9_scope_v1`) from inside the view
  model pass (one empty triangle, `cam.Start3D` with a 508 x 508 viewport) and draws a window mesh with it; a guard
  that refused 3D draws into render targets during the view model pass would turn the windows black.
- MW Base's thermal picture draws other entities (the hands, NPCs and players) at blend 0 from inside its optic; drawn
  outside MW Base's own view model pass, that runs MW Base's view model again. Any guard that moves a callback out of
  the view model pass may meet the same re-entry.
- A general lesson for the guard: an add-on that draws with the stencil buffer (masks, cut-outs, "only inside this
  outline") loses that mask under the path tracer, which ignores the stencil; only what is drawn after the frame's first
  screen read keeps it.

## Draft reply to the reporter

> Thanks for the report and the screenshots, and sorry for the earlier answer: it was not your graphics card. MW Base
> draws its scopes with a stencil trick (it cuts the lens out of the scope and draws the crosshair only inside that
> hole), and RTX Remix's path tracer has no stencil, so it drew the scope's glass (MWB Extend Attachment's glass texture
> is that green disc) and hid the crosshair behind it. The next update of the RTX package fixes this: the path tracer
> now looks through the lens at the zoomed view, and the crosshair and the lens's rim are drawn over the picture as they
> are without RTX; thermal scopes show their thermal picture and the red dots and holographic sights of those add-ons
> show their reticle again. If a scope still looks wrong after the update, please post a screenshot with the output of
> `rtx_patcher_mwbase_status` from the console.
