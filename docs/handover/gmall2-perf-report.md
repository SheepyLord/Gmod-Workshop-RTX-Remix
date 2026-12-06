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

## More trade-offs at the user's 4K (the user's second message)

The user's answer to the culling: still unplayable, "tradeoff and aggressive approach is okay"; Codex had a PoC game
running during the first round's launches. The second round ran at the user's own 3840x2160 with their settings, DLSS
(Auto, Performance at 4K, read from `RemixConfig.GetUpscalingState`) and DLSS frame generation, and each launch waited
for other game clients to close (Codex's dedicated server, 22 ms of CPU a second, kept running; it restarts it, so a
client of its own between launches cannot be ruled out). Frame times are the game's frames; frame generation shows
about twice as many.

At 4K the GPU stays at 92-96 % in the mall (nvidia-smi, aligned with each window), so the CPU-side options matter less
there than at 1920x1080. Stacked within launches, at the bookstore and the main hall:

| Trade-off | Frame at 4K | Kept |
| --- | --- | --- |
| At most 3 path bounces (`rtx.pathMaxBounces`) | 5-7 ms less | yes |
| Direct light from 8 initial and 2 spatial samples (the package's default map config sets 32 and 4) | about 1 ms | yes |
| PVS instead of PAS | 0-2 ms (8 ms at 1920x1080) | yes |
| DLSS Ultra Performance | 5-10 ms | no: the player's setting, which the add-on cannot read back; switching it stalled the game about 30 s |
| Window glass off, lights within 1,500-2,000 units, volumetrics off, BSP node culling | 0-2 ms each, within the noise | no |
| Ropes, particles and decals off, prop entities beyond 1,500 units hidden | 0-6 ms at 4K | no |

The remaster now defaults to PVS (`ggrtx_vis pvs`; a `pas` kept from the earlier default moves once, recorded in
`ggrtx_vis_default`) and `ggrtx_fast 1` (the bounces and the direct light, put back on leaving the map to the runtime's
12 and the default map config's 32 and 4). Against the published settings in one launch: main hall 53.7 to 49.5 ms,
food court 43.5 to 38.7-41.9 ms, bookstore 57.7 to 54.7 ms; the pictures the same at these views. Frames at one view
swung between 25 and 57 ms from launch to launch, so these are comparisons within a launch. Item 3850281578 updated as
`0.0.0-dev.202612060527+b95069bf` (the fork branch's `eaa51ef`).

## Found on the way: a crash at the map's start

Seven of seventeen field launches on 2026-12-05 closed at the map's start with the same access violation, before any
probe ran: `shaderapidx9.dll+0xd871` (`mov eax, [r8+0x1c]`, `r8` a null member at `+0x28` of the static object at
`shaderapidx9.dll+0x9d930`), on the main thread, the material system's render thread idle in a wait. The near frames are
`materialsystem.dll` (`+0x38cad`, `+0x37401`, `+0x1ed0c`) and `engine.dll` (`+0x12d8ea`, `+0x1346f2`); the console's
last line is the remaster's second `rtx_api_map_lights_autospawn 1 -> 0`, right after gmRTX's per-map config and the
RTX pipeline's first material batch. An earlier reading of this section blamed the RTX fixes' `FinalModelReload` from
`datacache.dll` frames deeper in the stack: those were stale, the first model flush had finished before, and a launch
with that hook removed (a scratch add-on, removed after) crashed the same way. The three launches of 2026-12-04 with the
package `6de271ac` had none; the fixes module has not changed since 2026-12-03. Not fixed here; the dumps are kept under
`out/gmallperf/crash/` (they hold the field's paths).
