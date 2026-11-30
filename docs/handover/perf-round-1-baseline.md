# Performance round 1: baseline and candidates

Claude, 2026-11-29. This is step 1 of the round the user asked for that day (higher FPS and less VRAM in RTX
sessions, the same picture, each gain proven): the measurements before anything was changed, and the ranked list
the user picked from. They picked frame time 1, 2 and 5 and VRAM A and C; the rest of the list is open and recorded
in [ROADMAP.md](../ROADMAP.md#performance-round-1-2026-11-29). Evidence is in the main checkout's `out/perf1`
(ignored by git); the two measuring tools (`tools/qa/cpu_sampler.py`, `tools/qa/gpu_trace_report.py`) were written
by Codex, reviewed and used here.

**Measured** means a number read in a game session of this round. **Inferred** means worked out from measured numbers
and the code, and not yet proven by an A/B.

## What was measured, and how

- **Package:** the published `0.0.0-dev.20261128213619+627cf7f5`, runtime `d3d9.dll` `8ff297c5…` (patches through 0124),
  in the PoC, with the Modern House RTX pack and the Agency remaster pack deployed and nothing else from the Workshop.
- **Computer:** RTX 5090, Ryzen 9 9950X3D, 64 GB. DLSS Ray Reconstruction with frame generation at three presented
  frames per rendered frame (read from the GPU captures). Every number below is for **rendered** frames.
- **Settings:** the user's launch line (`-tickrate 120`), ToPBR on, Enhanced sky at 13:00 with the clock stopped, the
  PoC's own `user.conf` (it differs from the user's game in a few options, see Limits).
- **Scenes:** gm_construct (control); four imported characters as NPCs on gm_construct, idle and with one dancing
  (Characters B, C and D copied from the user's library for the session, and the package's Linlong); Modern House RTX,
  the courtyard standing still and the hallway walked as in the last round; gm_csgoagency at its first spawn point,
  standing still and turning.
- **Sizes:** 1600x900 (two launches a map), 3840x2160 (three launches a map), and 1920x1080 with the low tier and the
  minimum memory profile, which is what an 8 GB card gets (the budgets, not the speed, of such a card).
- **Per window:** 12 s of frame intervals taken in `PostRender`, two windows a scene and launch. Ranges below are over
  launches.
- **CPU:** each thread's CPU time between the window markers, and a sampling profile (500 samples a second on ten
  threads, with symbols for the runtime, the fixes' module and the Model Hotloader's natives).
- **GPU:** the Vulkan profiler layer of the last round, one capture of about 60 rendered frames a scene at 4K.
  Command intervals include scheduling and are not guaranteed recoverable time; DLSS, frame generation and the
  radiance cache do most of their work outside the recorded commands.
- **VRAM:** the runtime's own counters at the end of each scene, its allocation census (every allocation by name), the
  loader's telemetry for peaks, and the companion's telemetry of the user's own session of 2026-11-29.

## 1. Frame time (measured, PoC)

### 3840x2160 (three launches a map)

| Scene | Rendered FPS | Median ms (range over launches) | 99th percentile ms (range) | What limits it |
|---|---:|---|---|---|
| gm_construct, empty | 100.0 | 9.97 (9.92-10.05) | 12.85 (12.74-12.86) | GPU (98 % busy) |
| gm_construct, four characters idle | 83.1 | 11.88 (11.82-12.14) | 17.02 (16.61-17.54) | the CPU pipeline: same GPU commands as empty (7.8 against 7.6 ms) |
| gm_construct, four characters, one dancing | 82.3 | 11.97 (11.86-12.35) | 17.04 (16.98-17.37) | as above |
| Modern House RTX, courtyard, still | 66.8 | 14.89 (14.86-15.01) | 20.11 (19.82-20.93) | GPU (99 %) |
| Modern House RTX, hallway, walking | 70.9 | 13.91 (13.75-14.08) | 19.32 (18.80-19.35) | GPU (99 %) |
| gm_csgoagency, still | 60.7 | 16.41 (16.39-16.44) | 24.52 (24.22-24.54) | CPU: Source's render thread (15.7 of 16.4 ms; GPU 88 %) |
| gm_csgoagency, turning | 60.0 | 16.54 (16.53-16.59) | 24.50 (24.05-24.52) | as above |

### 1600x900 (two launches a map)

| Scene | Rendered FPS | Median ms (range) | 99th percentile ms (range) | What limits it |
|---|---:|---|---|---|
| gm_construct, empty | 217.0 | 4.56 (4.50-4.61) | 7.62 (7.51-7.73) | GPU (90 %) and the main thread |
| gm_construct, four characters idle | 84.7 | 11.66 (11.58-11.74) | 17.19 (16.75-17.62) | CPU pipeline (GPU 53 %) |
| gm_construct, four characters, one dancing | 84.4 | 11.74 (11.53-11.94) | 17.18 (16.90-17.47) | CPU pipeline |
| Modern House RTX, courtyard, still | 100.9 | 9.77 (9.72-9.81) | 14.75 (14.73-14.78) | CPU: render thread (9.5 of 9.8 ms) |
| Modern House RTX, hallway, walking | 101.2 | 9.78 (9.73-9.82) | 14.44 (14.33-14.56) | CPU: render thread |
| gm_csgoagency, still | 64.6 | 15.33 (15.32-15.33) | 22.96 (22.72-23.20) | CPU: render thread (15.2 of 15.3 ms) |
| gm_csgoagency, turning | 64.3 | 15.43 (15.41-15.45) | 23.10 (22.98-23.23) | CPU: render thread |

- The spread between launches is 1-2 % of the median. A change smaller than that is not a result.
- Dancing costs nothing over standing (the idle NPCs animate too).
- The 99th percentile is 1.3 to 1.5 times the median everywhere: 2.5-4 % of the frames are long, about every half
  second. Section 6 says what that is and is not.

## 2. Where the CPU time of a frame goes (measured, sampling profile)

CPU milliseconds per rendered frame. "Engine" is Source's own code on that thread.

| Scene (frame ms) | Main thread: Lua / engine / natives | Render thread: engine / runtime / fixes / Hotloader | Waiting in buffer locks | Runtime command thread |
|---|---|---|---:|---:|
| gm_construct, empty, 900p (4.56) | 3.91: 2.02 / 1.83 / 0.05 | 3.68: 1.14 / 1.62 / 0.82 / 0.01 | - | 2.64 |
| four characters, 900p (11.74) | 8.59: 4.00 / 3.53 / 1.03 | 8.13: 1.67 / 4.47 / 1.22 / 0.60 | **41 % of the render thread's time** | 7.11 |
| Modern House courtyard, 900p (9.77) | 7.59: 3.39 / 4.06 / 0.10 | **9.55**: 4.34 / 2.89 / 2.14 / 0.02 | 3 % | 5.60 |
| Modern House hallway, 900p (9.78) | 7.78: 3.25 / 4.40 / 0.09 | **9.54**: 4.50 / 2.83 / 2.01 / 0.01 | - | 6.07 |
| gm_csgoagency, 900p (15.33) | 9.61: 5.00 / 4.39 / 0.18 | **15.16**: 7.19 / 4.12 / 3.63 / 0.02 | 2 % | 8.66 |
| four characters, 4K (11.97) | 8.44: 3.96 / 3.33 / 1.11 | 7.76: 1.60 / 4.25 / 1.21 / 0.56 | **41 %** | 7.56 |
| Modern House courtyard, 4K (14.89) | 8.67: 3.81 / 4.70 / 0.13 | 10.38: 4.55 / 3.75 / 1.98 / 0.00 | 2 % | 6.28 |
| gm_csgoagency, 4K (16.41) | 9.49: 4.90 / 4.36 / 0.15 | **15.72**: 7.47 / 4.29 / 3.73 / 0.02 | 2 % | 9.27 |

Other threads (thread times, measured): the runtime's two geometry workers use 94-99 % of a core each in every scene,
most of it polling (known, ADR 0243: they sleep only after 1 ms without work); the frame generation pacer uses half a
core or more; with four characters the Hotloader's 30 workers use about 26 ms of CPU per frame for 4.8 ms of work its
own profile accounts for (physics 3.0 ms, deform 1.8 ms). None of these is on the path that sets the frame time on this
16-core computer.

What the main thread's Lua is (hook report, measured, ms per frame): with four characters `MMDHL.Shadows` 1.75 and the
light updaters 1.3; on gm_construct the light updaters 1.0 and the outline scan (`nativeloader_model_layers`) 0.25; on
Agency the glass draw (`NLGlass.Draw`) 2.1, the outline scan 0.30, the category manager's drain 0.19; on Modern House
the glass draw 0.2-0.4 and the outline scan 0.29. LuaJIT's compiler is on. The profile sees 3.3 to 5.0 ms of Lua where
the hook report names 1.7 to 4.0 ms: the rest is Lua outside hooks (entity methods, panels, timers), not split
further (the game's LuaJIT has no built-in profiler).

## 3. GPU passes at 3840x2160 (measured, one capture a scene)

Median milliseconds per rendered frame of the recorded commands.

| Pass | gm_construct | four characters | courtyard | hallway | Agency |
|---|---:|---:|---:|---:|---:|
| Indirect light (path tracing) | 1.62 | 1.49 | 4.06 | 3.12 | 2.68 |
| Primary rays | 1.74 | 0.76 | 1.84 | 1.44 | 0.74 |
| Reflections and glass (PSR) | 0.03 | 0.03 | 0.56 | 1.43 | 0.88 |
| Direct light: RTXDI initial + temporal + spatial | 1.14 | 1.17 | 1.99 | 2.30 | 1.59 |
| Direct light integration, NEE and its cache | 0.54 | 0.54 | 1.20 | 1.36 | 1.24 |
| Acceleration structures (BLAS + TLAS) | 0.85 | 0.65 | 0.87 | 0.85 | 0.98 |
| Buffer copies outside any pass | 0.00 | **1.72** (296 a frame) | 0.00 | 0.03 | 0.01 |
| Enhanced sky (all of its passes) | 0.20 | 0.19 | 0.19 | 0.16 | 0.20 |
| Composite, tone mapping, bloom, sharpening, motion blur, lens | 0.72 | 0.72 | 0.76 | 0.88 | 0.78 |
| **Sum of the recorded commands** | **7.64** | **7.79** | **12.30** | **12.27** | **9.57** |
| Interval between rendered frames while profiled | 10.23 | 13.16 | 15.42 | 15.76 | 17.35 |

- The difference between the sum and the interval is work the capture does not see (DLSS Ray Reconstruction, frame
  generation, the radiance cache) and, where the CPU limits the frame, idle GPU time (Agency: 7.8 ms of 17.4).
- Frame generation takes 1.9 ms of each rendered frame in the courtyard (measured by switching it off in the same
  launch: 65.3 to 74.5 rendered FPS, and 0.27 GB of VRAM).
- The Enhanced sky is cheap now and is the faster sky: Standard is 3.0 ms a frame slower in the courtyard (65.3 against
  54.8 FPS) and 1.9 ms slower indoors (68.8 against 60.9 FPS), measured A B A B in one launch.
- A merged acceleration structure of static geometry is rebuilt in full every frame while nothing moves: 300
  geometries and 67,316 triangles in the courtyard, 1,487 geometries and 581,792 triangles on Agency, 10,427 triangles
  for the held physics gun everywhere.

## 4. VRAM (measured)

The runtime fills the budgets it is given, so every number names its budget. "Driver" is what the driver has
allocated for the game (DXGI). The PoC's card is the 32 GB RTX 5090 in every row; the "8 GB settings" rows run the low
tier and the minimum memory profile on it (game-texture budget 2 GiB, CPU copies released).

| Scene | Size and settings | Driver | Game textures | Replacement textures | Remix targets | Micromaps | Buffers |
|---|---|---:|---:|---:|---:|---:|---:|
| gm_construct, empty | 4K, high | 6.88 GB | 0.93 | 0.35 | 1.85 | 0.31 | 0.41 |
| gm_construct, four characters | 4K, high | 7.92 GB | 1.58 | 0.45 | 1.85 | 0.57 | 0.41 |
| after their removal, and after `rtx_flush_textures` | 4K, high | 7.92 / 7.18-7.20 GB | 1.58 / 1.06-1.34 | 0.45 / 0.34 | 1.85 | 0.57 / 0.03 | 0.41 |
| Modern House courtyard / hallway | 4K, high | 7.61 / 8.28 GB | 1.06 | 0.82 / 1.13 | 1.85 | 0.40 | 0.41 |
| gm_csgoagency | 4K, high | 7.59 GB | 1.00 | 0.65-0.76 | 1.88 | 0.33 | 0.41 |
| gm_construct, empty / four characters | 900p, high | 3.62 / 4.66 GB | 0.24 / 0.89 | 0.35 / 0.45 | 0.66 | 0.31 / 0.46 | 0.17 |
| gm_construct, empty / four characters | 1080p, 8 GB settings | 3.05 / 4.42-4.76 GB | 0.32 / 0.96 | 0.12 / 0.24 | 0.68 | 0.07 / 0.33-0.39 | 0.15 |
| Modern House courtyard | 1080p, 8 GB settings | 3.78 GB | 0.44 | 0.25 | 0.68 | 0.40 | 0.15 |
| gm_csgoagency | 1080p, 8 GB settings | 3.82 GB | 0.39 | 0.19 | 0.69 | 0.33 | 0.15 |

Peaks over whole series, loading included (the loader's telemetry, a sample every 10 s): 8.46 GB at 4K, 4.66 GB at
900p, 4.76 GB at the 8 GB settings. The driver's figure is 1.2 GB (900p) to 1.9 GB (4K) above what the runtime's own
allocator holds: DLSS, frame generation and the radiance cache allocate outside it.

**What is inside, from the allocation census (4K, four characters, 1,581 MB of game textures and 1,851 MB of targets):**

- **The game's own full-screen render targets: 685 MB at 4K** (12 colour targets of 33 MB, 6 depth buffers of 42 MB,
  one R32F), 172 MB at 1080p. They scale with the screen; under path tracing most of the engine's post-processing
  that they serve is not shown. How many the frame still uses is not measured.
- **Imported characters' textures are uncompressed** (RGBA8888 with mips, 45 to 144 MB a character on the GPU and on
  disk): 0.65 to 0.78 GB for the four, the same on the 8 GB settings.
- **Removed characters keep their textures on the GPU**: 0.65 GB after the four were removed, 45 s later still, in every
  launch; a manual `rtx_flush_textures` released 0.23 to 0.59 GB of it within ten seconds in six launches and nothing
  in one.
- **The Enhanced sky's targets: 812 MB at 4K, 396 MB at the 8 GB settings** (volumes that do not scale with the screen:
  froxels 100 MB, cloud density and shadow volumes about 220 MB, a 2048 sky probe 101 MB). After a switch to Standard
  in the same session both skies' targets stay (2.07 against 1.85 GB).
- **Night sky images are resident at 13:00**: 268 MB on the high tier (four 8192-pixel images), about 90 MB on the low
  tier (4096 pixels).
- Path tracing targets 683 MB at 4K (1080p internally), frame generation 200 MB, post effects 158 MB; buffers 412 MB,
  of which the radiance cache 222 MB and RTXDI's reservoirs 134 MB.
- Replacement textures follow what is drawn: the two map packs hold 5.3 GB on disk and 0.35 GB on gm_construct.

## 5. The user's own game (measured from its own telemetry, no launch)

The companion's VRAM telemetry of the user's session of 2026-11-29, 02:37 to 04:33 UTC (4K, the user's add-ons):

| | Session start | Mid session | Session end |
|---|---:|---:|---:|
| Driver allocation (budget 32.9 GB) | 8.1 GB | 13.8-16.0 GB | 18.9 GB |
| Game textures (budget 8,046 MiB = a quarter of the VRAM) | 1.2 GB | 6.1 GB | 8.7 GB |
| Replacement textures | 1.4 GB | 1.9 GB | 2.0 GB |
| Remix targets | 1.75 GB | 1.75 GB | 1.75 GB |
| Opacity micromaps | 0.05 GB | 0.8-1.5 GB | 1.4 GB |
| Allocated by the runtime but unused (pool) | 1.1 GB | 0.9-1.6 GB | 2.3 GB |

Game textures rise in steps (1.2, 2.6, 4.1, 5.9, 6.6, 7.1, 8.6 GB) and stay at the budget: on this card they are only
released above 8 GB. An 8 GB card's budget is 2 GB.

### One session in the game itself (measured, 2026-11-29 07:50 local)

Modern House at 3840x2160 with the user's add-ons and settings as found (Enhanced sky, time passing, `rtx_topbr_enabled`
0, frame rate cap 300). The game quit normally with no Lua error; `client.vdf` and `server.vdf` were put back to their
bytes from before, the two new lag report files were archived and removed, nothing else changed.

| View | Rendered FPS | Median ms | 99th percentile ms | The same view in the PoC (4K) |
|---|---:|---:|---:|---|
| Courtyard, still | 62.7 | 15.7 | 22.3 and 26.0 | 66.8 FPS, 14.9 ms |
| Hallway, walking | 65.8 | 14.9 | 21.3 | 70.9 FPS, 13.9 ms |

- The GPU limits it (99 % busy). Main thread 11.7 ms of CPU a frame (Lua 5.9, engine 5.5), render thread 11.3 ms
  (engine 5.1, runtime 4.0, the fixes' module 2.1), runtime command thread 7.4 ms.
- Hooks take 3.2-3.4 ms of every frame. The first four are the package's: the outline scan 0.37-0.39 ms, the glass
  draw 0.21-0.37 ms, `MMDHL.Shadows` 0.15-0.17 ms, the category manager's drain 0.14-0.16 ms. The user's own add-ons
  follow at 0.10-0.13 ms each.
- VRAM in this fresh session: driver 7.7-8.1 GB, game textures 1.28 GB, replacement textures 1.0-1.3 GB, targets
  1.72 GB, micromaps 0.3-0.4 GB.

## R13's open items, checked

- **"Remix mods that preload every texture held about 11 GB from each start": no longer true.** Measured: 1.4 GB of
  replacement textures at the start of the user's session of 2026-11-29 and 2.0 GB at its end, with about 140 GB of
  mods on disk; in the PoC 0.35 GB on gm_construct with 5.3 GB of map packs deployed. R13-F's patch 0030 (a material's
  textures load at its first draw) did this.
- **"Removed characters kept their GPU images until the map changed": still true below the budget.** Measured above:
  0.65 GB for four characters stays after removal. It is released above the game-texture budget (a quarter of the
  VRAM, 60 s idle), at a map change, and mostly by `rtx_flush_textures`.

## 6. Long frames (measured)

2.5 to 4 % of the frames take 1.25 times the median or more, in a rhythm of about half a second (Agency: every 33rd
frame). Tested A B A B inside one launch:

| Test | Result |
|---|---|
| Lua's garbage collector stopped for the window (gm_construct 900p, courtyard 4K, Agency 4K) | no change: it is not the collector |
| The glass draw hook silenced (Agency 4K) | 99th percentile 24.6 to 21.0 ms, median unchanged (16.7 ms) |
| The light updaters silenced (gm_construct 900p) | 99th percentile 7.6 to 6.4 ms, median 4.60 to 4.21 ms |
| The category manager's drain or the outline scan silenced | no change |

What remains after that (Agency: 21 ms against a 16.7 ms median) is not explained yet.

## 7. Candidates, ranked

Costs are measured unless marked. Gains are **inferred** until built and measured A against B. None of the first eight
changes what a player sees.

### Frame time

| # | What it is | Measured cost | Expected gain (inferred) | Risk | Picture |
|---|---|---|---|---|---|
| 1 | **Buffer locks wait for the runtime's whole command queue.** The Model Hotloader rewrites its character meshes in place each frame (`BeginModify` on static meshes, in a ring of slots so that nothing should have to wait). The runtime's `LockBuffer` waits for its command thread to finish everything on every such lock: it carries DXVK's bookkeeping of which command last used a buffer, but the lock path does not use it (upstream DXVK waits only for that command, as far as I know its code: read in the runtime's source, not compared with upstream's in this round). Runtime, Direct3D front end. | With four characters the render thread spends **41 %** of its time in that wait, at 900p and at 4K; the frame goes from 4.56 to 11.7 ms (900p) and from 9.97 to 11.9 ms (4K) while the GPU's recorded commands stay at 7.6-7.8 ms | 4K: 11.9 towards 10.3 ms (83 to about 97 FPS). 900p: 11.7 towards 8.6-9 ms (84 to 110-115 FPS). Also any add-on that rewrites a mesh in place | low to medium: finishes a mechanism the runtime already has | same |
| 2 | **The fixes' texture tracker compares names as text on every material bind** (`SetCurrentMaterial`, `Hook_SetTexture`, `Hook_Bind`: lower-casing, prefix filters, string hashing, a lock). Remember the answer per material. Fixes' native module. | 0.8 ms (gm_construct), 2.0-2.1 ms (Modern House), **3.4-3.7 ms (Agency)** of every frame on Source's render thread, the thread that limits Agency at 4K and all three maps at 900p; 2.1 ms in the user's own game on Modern House | Agency 4K: 16.4 towards 13 ms (61 to about 77 FPS, then the GPU limits). Agency 900p: 15.3 towards 12 ms. Modern House 900p: 9.8 towards 7.9 ms. Nothing where the GPU limits (Modern House 4K) | low to medium (a cache; its invalidation is the care) | same |
| 3 | **The runtime's own work per draw on the render thread**: looking a texture up in each category's option list (0.10-0.38 ms), queueing hash jobs (0.15-0.47), copying draw records (0.1-0.4), texture processing (0.07-0.3). | 1.6 ms (gm_construct), 2.9-3.8 ms (Modern House), 4.1-4.3 ms (Agency) in total | 0.4-0.9 ms on the big maps from the first four functions | medium (every draw passes here) | same |
| 4 | **Static geometry's merged acceleration structure is rebuilt every frame** although nothing moves (what the last round's repeated-mesh change reduced in part). Runtime. | 67,316 triangles a frame in the courtyard, 581,792 on Agency; 0.5-0.9 ms of GPU commands at 4K and 0.3-0.5 ms on the runtime's thread | up to 0.5 ms where the GPU limits (courtyard 4K: 3 %) | medium to high (ADR 0276's code) | same |
| 5 | **The glass draw hook** poses and draws every pane of the map every frame with five state calls each. Package Lua (ours). | 2.1 ms of main-thread Lua on Agency, 0.2-0.4 ms on Modern House; it causes long frames (section 6) | Agency: 99th percentile down by up to 3.6 ms; 2 ms of main-thread headroom | low | same |
| 6 | **The Model Hotloader's per-frame Lua** (`MMDHL.Shadows`): 0.44 ms a character, of which 0.16 ms waits for the natives' deform step. Becomes the limit for character scenes once 1 is done (main thread 8.4-8.6 ms). | 1.75 ms with four characters | up to 1 ms with four characters | low to medium | same |
| 7 | **Light updater helpers on maps with fewer than 256 lights**: every helper is drawn every frame. | gm_construct (142 helpers): 1.0-1.3 ms of main-thread Lua; silencing them: median 4.60 to 4.21 ms, 99th percentile 7.6 to 6.4 ms | drawing them from native code: up to 0.4 ms and the long frames. The existing list for big maps, switched on for small ones, measured only 2 % (4.60 to 4.52 ms) and has ADR 0144's limit (a light out of view can miss for two seconds beside a gunshot's flash) | medium (native), low (list) | same (native); the list's known limit outside the view |
| 8 | **The outline scan** (`nativeloader_model_layers`) looks at 256 material slots every frame, whatever the frame rate. | 0.25-0.37 ms of main-thread Lua, 0.37-0.39 ms in the user's game, where it is the largest hook; silencing it changed no frame time in the PoC | main-thread headroom only | low | same |

Not candidates, with the reason: the runtime's geometry workers (two cores polling; ADR 0243 already made them sleep
when idle; no frame time on this CPU); the frame generation pacer (half a core, NVIDIA's code); Lua's garbage collector
(measured: not the cause of long frames); the Enhanced sky (0.2 ms of commands, and 2-3 ms faster than Standard).

### VRAM

| # | What it is | Measured | Expected gain (inferred) | Risk | Picture |
|---|---|---|---|---|---|
| A | **Removed characters' textures stay on the GPU** until the game-texture budget (a quarter of the VRAM) is exceeded, the map changes or a manual flush. Release a character's textures some minutes after its last use, whatever the budget. | 0.65 GB for four characters, unchanged 45 s after removal; the user's session ended with 8.7 GB of game textures against 1.2 GB at its start | the user's card: several GB at the session's end and peak; an 8 GB card: what stays under its 2 GB budget | low (the release path exists; a second trigger). A character that returns loads again: one long frame (R13: 0.1-0.3 s) | same |
| B | **The game's own full-screen render targets** get their memory at creation. Give it at first use. | 685 MB at 4K, 172 MB at 1080p (12 colour, 6 depth, 1 float target) | up to those figures; how many of the 19 the frame never touches must be counted first (a cheap counter) | medium | same |
| C | **Night sky images stay loaded by day.** Load towards dusk, release after dawn. | 268 MB (high tier), about 90 MB (low tier) at 13:00 | those figures by day | low to medium (one load at dusk) | same |
| D | **After a switch between the two skies both keep their targets.** | 2.07 against 1.85 GB of targets after one switch at 4K | 0.2 GB or more, only for players who switch | low | same |

### Options with a trade-off (not built unasked; each needs your decision and a before/after picture)

| Option | Measured | Trade-off |
|---|---|---|
| Characters' textures compressed on the GPU (BC7) | they are uncompressed: 45-144 MB a character, 0.65-0.78 GB for four, the same on an 8 GB card | about a quarter of that memory; a near-identical but not identical picture; medium to high risk (where to compress) |
| A smaller Enhanced sky for the low tier | its targets are 396 MB of the 681 MB an 8 GB card's settings hold (812 MB at 4K) | coarser distant haze and clouds |
| Opacity micromaps off, or a smaller budget | 0.33-0.57 GB in the PoC, 1.2-1.5 GB in the user's session; off: courtyard 65.3 to 63.3 FPS, Agency unchanged | 3 % slower where the GPU limits |
| Frame generation at two instead of three presented frames | off altogether: courtyard 65.3 to 74.5 rendered FPS and 0.27 GB less | fewer presented frames |
| Direct-light samples (32 to 8), radiance cache training (4 to 2) | not measured again; the study of 2026-11-27 in the user's game: +2.4 and +0.9 to 1.3 FPS | more noise in motion |

### What was picked

The user picked frame time 1, 2 and 5 and VRAM A and C (2026-11-29: "Record the remaining candidates, clean up H
drive and build 1, 2, 5, A, C"). They are the two largest measured costs, one cheap fix for long frames, and the two
memory items with the clearest gain for the least risk. Of the rest: B needs a count of how many of the 19 targets a
frame uses, 6 shows only once 1 is done, 3 and 4 carry more risk for less than a millisecond each, 7 and 8 are small.

Where the GPU limits the frame (Modern House at 4K, in the PoC and in the user's game), no candidate without a
trade-off is worth more than about 3 %: there the options table is what is left.

## 8. The 8 GB player

- **Memory fits in these scenes** (the 8 GB settings on the PoC's card): 3.1 GB on gm_construct, 3.8 GB on Modern House
  and Agency, 4.4-4.8 GB with four characters, 4.8 GB at the series' peak. What a card of that size would add (its
  own desktop, other programs) is not in these numbers.
- **What holds it there** (census at 1920x1080): four characters' textures 0.75 GB, the Enhanced sky's targets
  0.40 GB of 0.68 GB of targets, the game's own full-screen targets 0.17 GB, micromaps 0.1-0.4 GB.
- **Frame time on these settings on this computer** (one clean launch): gm_construct 219 FPS, four characters 81 FPS,
  Agency 64 FPS: the same CPU limits as at 900p. The speed of an 8 GB card itself cannot be measured here.
- **A six-core stand-in did not work as one.** Keeping the game on the first twelve logical processors of this CPU
  made the character scene faster (81 to 98 FPS, 12.25 to 10.1 ms) and Agency a little slower (63.6 to 61.3 FPS).
  This CPU has two different halves, and the twelve are its V-Cache half; the result says that the character
  pipeline, with its waits between threads, is sensitive to where its threads run, not what a six-core CPU does.

## 9. Ideas for the loader (none built, none needed for the list above)

- None of the candidates needs the loader.
- An observation only: on a CPU with two unlike halves (this 9950X3D) the game ran its character scene 20 % faster
  when kept on one half. Whether Windows already does that for the Steam-started game was not checked. A loader
  setting for the game's processors would be the place if it turns out to matter after candidate 1.

## 10. Limits of this baseline

- **The PoC is not the user's game.** It has none of the user's add-ons, and its `user.conf` differs from the game's in
  a few options (the PoC's sets `rtx.risLightSampleCount` 32 and `rtx.di.maxHistoryLength` 1; the game's sets
  volumetrics on). The one session in the game shows the same views 6-7 % slower than the PoC.
- **Characters were measured without their PBR packs** (the PoC has only Linlong's). Their replacement textures in
  the user's game come on top: the user's own telemetry in section 5 is the measure for that.
- **Scenes were not combined.** The characters were measured on gm_construct only. Whether their cost shows on a map
  the GPU already limits at 4K (Modern House) is not measured.
- **Expected gains are inferred** from where time is spent. The first build step measures each one A against B.
- **GPU pass times** are command intervals of one capture a scene; DLSS, frame generation and the radiance cache are
  outside them. The frame-time numbers do not depend on them.
- **A first 1920x1080 series** was disturbed by a build running on the same
  computer and is not used for frame times; section 8 quotes the clean repeat.
- **Not measured:** an 8 GB card, a slower CPU, multiplayer, VR, the Standard sky's own memory, ToPBR on in the
  user's game, tick rates other than 120.

## Evidence

- Series folders in the main checkout's `out/perf1` (their copies of the deployed packages were removed in the
  cleanup of 2026-11-29; the tables, logs, pictures and traces stay): `a-h900`, `b-h4k`, `c-l1080`, `c3-l1080` (frame times), `e-cpu-h900`, `h-cpu3-h900`,
  `e-cpu-h4k` (CPU profiles, the 4K census), `d-trace-h4k-a`, `d-trace-h4k-b` (GPU captures and their reports),
  `t-toggle-h4k`, `t-toggle-h900`, `t2-toggle-h4k`, `t2-toggle-h900` (toggles), `f-census-l1080`, `f2-census-l1080`
  (the 8 GB settings), `c2-l1080-6core`, `field-1` (the game itself). Every PoC series restored the PoC and verified it.
- Drivers and probes: `perf_run.py`, `field_run.py`, `nlperf_probe.lua`, `nlperf_server.lua`, the viewers beside them.
- Tools on `perf-round-1` (two commits by Codex, reviewed, 17 tests): `tools/qa/cpu_sampler.py`,
  `tools/qa/gpu_trace_report.py`. Symbol files for the shipped fixes module and Hotloader natives were rebuilt from the
  pinned sources (no byte of code differs) under the worktree's `out/perf-symbols`.
