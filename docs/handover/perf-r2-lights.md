# F2. Light updater helpers

Package changes on `perf-r2-lights`, based on `8319f306`. The developer can switch between the
editor cone and the one-triangle helper in a single launch with `rtx_lightupdater_fast 0/1`.
Mode 1 is the default. The offline tests exercise the packaged Lua and model. Live light packets
and frame times remain for the user's PoC session. [Design and lighting inputs](../decisions/0287-a-one-triangle-light-updater-helper.md)

**Since then** (Claude, 2026-11-30): merged with round 2. The first game session showed that the helper was never
used: the file check compared the cone's DX80 and DX90 VTX with the sizes in the VPK directory, and the game's file
system serves `cone_helper.sw.vtx` (2,596 bytes) for both names. Commit `6e684e72` checks the cone's MDL and VVD and
the triangle's four files, and the harness's mocked game answers as the real one does. With it the game reports
`models/rtx_lightupdater/sample.mdl`, and the same view with the triangle and with the cone differs no more than one
state shot twice. Steps 2 and 3 of "In-game acceptance" below were not run: no per-thread timing, and the lights were
compared by pictures in one settled view, not draw by draw. [Round report](perf-round-2-report.md)

## Where a draw costs time

| Stage | Evidence |
|---|---|
| Lua and synchronous engine work | The supplied gm_construct measurement was 1.0–1.3 ms for 142 helpers. Timing the hook includes `DrawModel` up to its return. R28 measured 6.5–10.7 µs per helper there and 27–35 µs of whole-frame difference per omitted helper on the larger maps. Silencing the hook in the 1600×900 gm_construct baseline took the median from 4.60 to 4.21 ms and p99 from 7.6 to 6.4 ms. The threads overlap, so subtracting these times cannot price the render thread. [R28](R28-report.md) · [Round 1 baseline](perf-round-1-baseline.md) |
| Model and light selection | The stock v44 MDL and DX90 VTX in `hl2_misc` have one body part, one mesh, one material, one bone, one LOD and one 426-index strip. Source sets up bones and looks up the strongest eligible world lights at the lighting point, with dynamic lights in the engine's normal path. Studio flags, bounds, render group and material affect draw eligibility. In the PoC x64 `engine.dll`, `DrawModelEx` is at RVA `0xFCF00`. The illumination transform is at `0xFFEC2–0xFFF40` and the lighting-origin override at `0x104A2C–0x104A88`. The engine nominates the lights independently of the number of indices in the mesh. |
| Material-system worker and D3D9 | In queued mode studiorender consumes the queued `DrawModelInfo_t`, including its local light descriptions. The fixes put one-bone models on hardware lighting. In the PoC `shaderapidx9.dll`, RVA `0x12A88–0x12ACD` commits dirty enable bits and dirty descriptions for enabled slots. `D3D9DeviceEx::SetLight` and `LightEnable` update the D3D9 state (`src/d3d9/d3d9_device.cpp:1897–1919,1942–1969`). [Queued studio draws](../../packages/fixes/licenses/oversized-skinning/queued-draws/README.md) |
| Runtime lights | In the fork at `da3bc3404`, `D3D9Rtx::processRenderState` (`src/d3d9/d3d9_rtx.cpp:449–472`) collects every enabled slot when `DirtyLights` is set and queues `RtxContext::addLights` **before** `processTextures`. View and draw eligibility checks higher up still apply. `RtxContext::addLights` calls `SceneManager::addLight`, which handles conversion, replacements and game-light registration. The package allows 32 D3D9 slots. |
| Runtime geometry | The stock VMT binds `models/editor/cone_helper`. Its VTF in `hl2_textures` is 128×128 DXT5 with eight mips. Seed-zero XXH64 over the 16,384 top-mip bytes gives `0x2BA80B56086F3627`. In the classic layer this hash is absent from `rtx.ignoreTextures` (line 71) and present in `rtx.hideInstanceTextures` (line 119). Hidden goes through index handling, vertex and material hashing, replacement lookup, and scene-instance handling. Caches can reuse hashes, geometry and instances. The ordinary hidden instance gets a zero ray mask and is skipped when building GPU acceleration structures. See `d3d9_rtx.cpp:744–842,1437–1455`, `rtx_scene_manager.cpp:2041–2116`, `rtx_instance_manager.cpp:1712–1715` and `rtx_accel_manager.cpp:784–787`. [Hash convention](../../skills/mmd-remix-pbr/references/runtime-notes.md) |

R28 also tried the *different* `rtx_lightupdater/rtx_lightupdater` material, hash
`0xAC138F27DCFD8FA8`, with Ignore explicitly enabled. With 1,126 helpers the hook took 9.7 ms
in either case. The frame took 40.1 ms with that material versus 40.2 and 40.4 ms with the cone.
That comparison did not isolate the CPU time spent in the engine, the runtime front end or its
command-stream worker. Skipping studio lighting or suppressing every Hidden draw would change
lighting, capture or replacement behavior. [R28 research](../RESEARCH.md)

## Offline comparison

Each A/B/A/B block walked 142 stationary helpers for 40,000 views, with 5,680,000 calls to a
counting `DrawModel` in every block. One standalone LuaJIT run gave **2.13 / 1.42 / 1.93 / 1.62 µs
per view** with JIT and **10.43 / 8.13 / 11.78 / 8.93 µs** with `-joff`. These figures measure
the Lua loop with a fake entity API. There is no studio renderer or D3D9 device in this replay.
The model reduces submitted vertices from 179 to 3, indices from 426 to 3 and triangles from 142
to 1 per helper. The queued studio draw count stays at one. [Harness and benchmark](../../tools/tests/light_updater_harness.lua.md)

## Built files

The fixes part includes these four files under `models/rtx_lightupdater/` and the GPL model source
under `src/light-helper/`. The model was built with the PoC's x64 StudioMDL into an isolated game
folder under `out`. The compiler needs a scratch `gameinfo.txt` and access to the stock
`materials/models/editor/cone_helper.vmt` and VTF. With the supplied QC and SMD in the working
directory, run `studiomdl -nop4 -game <scratch-game> sample.qc`. The game directory given to
`-game` is the compiler's output destination.

| File | Bytes | SHA-256 |
|---|---:|---|
| `sample.mdl` | 1,740 | `99e225c1d807192741abe97755c0b4a126ac83e0121bc8b49bfceebe459d1520` |
| `sample.vvd` | 256 | `def0671bc3cfb6b3bbd467b1159554d43b333dd8e6e71d1f47e35bfcf9d2f007` |
| `sample.dx80.vtx` | 174 | `8ae0901e89a3ac332a20d7c42fa51b12cd0dd910b150970833bf3ba261bf631b` |
| `sample.dx90.vtx` | 174 | `6303f67f147a12f61cfed87c51696ecb5c1958a2ed890233df6a4ac776b254b4` |

All model files, sources and the Lua change went through `tools/inputs.py import`. The original
material comes from the mounted game. F2 uses the existing fixes binary.

## Verification

The 13 focused Python tests passed, including 45 Lua scenario runs and the compiled model
check. Repository conventions and deep package-input verification passed. The production fixes
part built offline. Its seven F2 payloads matched the index when read back from the GMA, and
Release `nlctl manifest` accepted it. Repeating StudioMDL under a private `subst` drive produced
the same four SHA-256s. The drive was released after the check.

The C++ Release build used four compile jobs. All 35 CTests passed both serially and in the final
`tools/build.ps1 -Config Release` run with the normal parallel test preset. Two earlier parallel
runs each failed one unrelated assertion, the loading window's visibility and the leftover-removal
test respectively. The visibility test also passed on its own.

## Runtime change to measure separately

At `src/d3d9/d3d9_rtx.cpp:449–463` in `D3D9Rtx::processRenderState`, reserve space for four
records on the first enabled slot and move the completed vector into the existing `EmitCs` lambda
with `[lights = std::move(activeLightsRT)]`. In the callback, pass `lights.data(), lights.size()`
to `addLights`. The current by-value capture deep-copies the array. Four 104-byte `D3DLIGHT9`
records cost an extra 416-byte payload copy per dirty draw.

Four is an initial capacity only. Keep iterating every enabled slot in its existing order and
emit the command in the same place, including empty snapshots. The callback owns its snapshot,
so later slot writes cannot change a queued draw's lights. The same view checks, frame boundaries
and texture processing then apply. A fresh packet with identical values in a later frame can
refresh a light's lifetime. Keep that packet. The existing timings do not establish the runtime
as the largest cost.

## In-game acceptance

1. Use the same settled gm_construct view at 1600×900 as the baseline. Set `rtx_lightupdater 1`,
   `rtx_lightupdater_all 0` and `rtx_lightupdater_debug 0`. Lock the sky and exposure for image
   comparisons. Switch `rtx_lightupdater_fast` through **0, 1, 0, 1** in one launch, warming each
   switch before timing. Use `rtx_lightupdater_status` to verify the requested model and 142
   submissions in each block for the baseline setup. Include the transition frame when checking lights.
2. Record the hook's ms/frame (`nativeloader_lag_report 5`), median and p99 frame time, and CPU
   ms/frame separately for the main thread, queued material worker and DXVK command-stream and
   geometry workers. Use equal windows and fixed thread identities. Repeat in the same fixed
   views on a map using ADR 0144's list, such as modern_house or gm_backrooms_classic.
   [CPU sampler](../../tools/qa/cpu_sampler.py.md)
3. Compare the ordered **enabled D3DLIGHT9 descriptions per eligible draw/view/frame** across
   matched runs, including type, position, direction, colour, range, attenuation and spot cone.
   Include a turn, a secondary view, an indoor texture light, a spotlight, and a moving lamp.
   One baseline light missing or changed in any matched frame fails parity, even if the helper
   counts agree. A spot or texture-lit patch flickering, a room dimming after a turn, or a moving
   lamp leaving a copy are visible failures. Compare fixed-scene images against a second capture
   of the same mode for path-tracing noise. A log of the first occurrence of each hash cannot
   check consecutive frames.
