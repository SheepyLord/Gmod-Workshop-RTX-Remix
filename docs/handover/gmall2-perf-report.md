# Garry's Mall 2 RTX: the frame rate (2026-12-05)

The user's report of 2026-12-05: Garry's Mall 2 (`gm_gmall_2`) with its RTX remaster (Workshop item 3850281578) does
not pass their performance gate, too laggy to play; changes to this repository and to the map's Lua were allowed. Work
by Claude in the user's field game (their add-ons and settings, single player, 1920x1080, every launch on a hidden
desktop and holding `out/r10/poc.lock`). Scratch drivers, probes and evidence stay under the git-ignored
`out/gmallperf/`.

## Where the frame went

Earlier, [gmall-pureclass-report.md](gmall-pureclass-report.md) recorded "15 ms per server tick". That was the tick
interval: the lag report's figure is the window divided by the ticks it counted (665 in 10 s). The server is not the
cost. Pausing it (`setpause`, the client still drawing) took 2.5 ms off a 55 ms frame.

One launch, 7 s per state, at the map's spawn (frame medians):

| State | Frame |
| --- | --- |
| As played | 55.1 ms |
| Server paused | 52.6 ms |
| `r_drawstaticprops 0` | 36.8 ms |
| `r_drawentities 0` | 30.4 ms |
| `r_drawworld 0` | 44.4 ms |
| `r_drawdisp 0` | 53.6 ms |

The GPU was 20-30 % busy (nvidia-smi, one sample a second), so the frame was the CPU's. `tools/qa/cpu_sampler.py` on
the game for 10 s:

| Thread | CPU ms per s | Where |
| --- | --- | --- |
| Render thread (queued material system) | 884 | studiorender 21 %, Remix's D3D9 front end 24 %, the RTX fixes module's per-draw hooks 16 %, materialsystem 11 % |
| Main thread | 794 | Lua 27 % (the user's add-ons: 974 client hooks), engine 15 %, server 9 %, client 9 %; 64 ms/s of file opens under the loader's open observer (whose, not found) |
| Remix `geometry-processing` (two) | about 890 each | two thirds spin waits (`ZwDelayExecution`, `QueryPerformanceCounter`) |
| `dxvk-cs` | 614 | |
| `dxvk-dlfg-pacer` | 567 | three quarters `QueryPerformanceCounter` |

So the cost was draws, and the count of them. The map has 12,184 entities (1,833 physics props, 1,334 dynamic props,
297 ropes, 2,884 light entities) and 6,050 static props of 1,508 models. gmRTX switches the engine's and the client's
frustum culling off (`rtx_patch_frustumcull_engine`, `rtx_patch_frustumcull_client`; `R_CullBox` returns 0 in both
DLLs), so every prop in the camera's PAS reached Remix every frame, those behind the camera too.

Measured and not decisive (1-5 ms each, in one launch): the remaster's 1,772 active lights, GUI Scaler's hook, physics
(`phys_timescale 0`), NPC AI, ropes, particles, decals, `r_worldlights 0`, the remaster's skybox, the fish tanks.

## The change: props culled to the view (the map's add-on only)

The remaster's add-on (`gm_gmall_2_rtx.lua`) sets both frustum patches to 0 while the map is loaded, as it already
scopes `r_novis`, `rtx_patch_forcenovis` and `rtx_patch_vis_pas`, 10 s after the map's entities exist so the props
around the spawn are drawn once first. Remix's object anti-culling (`rtx.antiCulling.object.enable`, on in the RTX
package's `classic_remix_defaults.conf`) keeps a static prop that left the view in the path-traced scene; this runtime
never keeps skinned, player or moving instances (`DrawCallTracker::garbageCollectReplacementInstances`). The world's own
surfaces stay unculled (`rtx_patch_cullnode` 1): the engine batches them by what is visible, and a batch that changed
with each turn would be new geometry to Remix. `ggrtx_cull 0` draws every prop again. No change in this repository's
package; the remaster's source is the fork branch `claude/gmall2-rtx` (local).

The anti-culling's limit stays the runtime's 10,000 instances (`rtx.antiCulling.object.*` is refused to Lua by the
fixes' option policy). It already held what the remaster's PAS visibility left out behind the camera; culling to the
view adds the props in the PAS behind the camera that were never in view.

## Checked in the user's game

The new autorun file was run in the field game through `poc_session.py --lua` before the upload, three views pinned
level with a `CalcView` hook (the spawn view looks straight up; 14 add-on `CalcView` hooks set aside for the run),
the player moved there with `setpos`:

| View | Culled, still | Culled, a full turn | Everything drawn |
| --- | --- | --- | --- |
| Food court | 51.3 ms (right after arriving) | 38.2 ms | 63.9 ms |
| Main hall | 32.9 ms | 35.4 ms | 79.8 ms |
| Bookstore atrium | 29.4 ms | 31.1 ms | 58.2 ms |

Screenshots of each view culled on arrival (props behind never drawn), culled after a full turn and with everything
drawn differ by what two shots of one view differ by (mean 2.6-3.8 of 255, the player's own arms aside). Turning showed
no hitches (p95 33-46 ms).

Measured and left to the user, not built: BSP node culling as well (4.5 ms more, the world's batches changing with the
view) and `ggrtx_vis pvs` (another 8 ms with everything culled; the rooms next door leave reflections and bounce
light). The RTX fixes' own custom renderer (`rtx_custom_render 1`, the world and static props as built meshes) gave
28 ms but is untested in this project and its Lua took 12.5 ms a frame there.

## Found on the way: a crash at the map's start

Five of eleven field launches today closed at the map's start with the same access violation, before any probe ran:
`shaderapidx9.dll+0xd871` (`mov eax, [r8+0x1c]`, `r8` a null member at `+0x28` of the static object at
`shaderapidx9.dll+0x9d930`), on the main thread inside `datacache.dll`'s model cache flush called by
`gmcl_rtxfixesbinarymain_win64.dll`. That is the RTX fixes' `FinalModelReload` (`cl_rtx.lua`, one second after
`InitPostEntity`): it sets `mat_queue_mode 0`, waits four frames, checks only the convar's text and calls
`RTX_ReloadModelsAfterHardwareSkinningSettings()`, whose `ForceModelReload` flushes `MDLCACHE_FLUSH_STUDIOHWDATA`. The
three launches of 2026-12-04 with the package `6de271ac` had none; the fixes module has not changed since 2026-12-03.
Not fixed here; the dumps are kept under `out/gmallperf/crash/` (they hold the field's paths).
