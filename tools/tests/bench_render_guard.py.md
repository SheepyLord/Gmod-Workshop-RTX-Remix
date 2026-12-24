# bench_render_guard.py

Offline comparison of the complete production render guard with an optional older guard. It runs
one of three workloads through [the LuaJIT harness](render_guard_harness.lua.md).
No game, install, third-party Lua or graphics driver is loaded.

```powershell
python tools/tests/bench_render_guard.py --out out/r8-compat/material-cost.json
python tools/tests/bench_render_guard.py --baseline-guard out/r8-compat/review-before-guard.lua --lookup-ms 1 --repeats 3
python tools/tests/bench_render_guard.py --workload drawing --baseline-guard out/guard/before.lua --repeats 5
python tools/tests/bench_render_guard.py --workload world --baseline-guard out/guard/before.lua --repeats 5
```

**Drawing** ([ADR 0511](../../docs/decisions/0511-the-render-guard-looks-a-drawing-calls-caller-up-once.md)): a frame of a
thousand 2D drawing calls, three times: a hundred framed elements as GMod's own skin draws them (one binding, nine textured
rectangles), twenty add-ons with twenty-five icons each, and five hundred painters that are made anew in every frame. The
native draws are empty, so the time is the guard's own share. Each row is the median of 500 frames after 100 to warm up,
and of all runs. An older guard comes from `git show <commit>:companion/nativeloader/lua/autorun/_nativeloader_guard.lua`.
The default receipt is `out/guard/drawing-cost.json`.

**World** (`world_bench`) measures 200 protected hooks, 1,000 model override resets, 200 indexed
overrides with ten clears, 200 material updates and 269 model matrix pairs in five separate trials.
The last trial uses a protected callback like the glass renderer with as many pairs as the panes on
gm_csgoagency. The setter, reset, matrix and switch doubles run outside the JIT so it cannot fold
the loop of engine calls. Each trial checks the
number of calls received and records the median time of 500 frames after 100 warmup frames. Each
row measures a separate workload. A separate sample with collection stopped for 20 frames gives
the growth of the Lua heap per frame in KiB, including the harness. This measures allocation traffic.
The default receipt is `out/guard/world-cost.json`.

**Materials** (`r8_material_bench`, the default) models the cost of missing material files.

Inputs: guard path (default: this checkout's companion), optional baseline path, number of fresh
process runs (default 3), minimum failed-lookup delay in milliseconds (default 1; range 0-10).
LuaJIT must be installed. Each case uses 1,200 distinct paths, or repeats the same 1,200 paths.
The mixed browser workload has 400 PNG, 400 JPG and 400 extensionless material names; the image
case has 600 PNG/600 JPG, including uppercase extensions. Trusted reads use the PBR-reader path;
trusted entity bindings use the hotloader path. Fresh render bindings use 1,200 separate materials.

The file.Read double represents each missing VMT as one complete failed search through 761
mounts, with a configurable minimum delay. Mount probes are a modeled counter (reads times 761),
not actual archive operations. Native Material is a cached in-memory double, independent of
file.Read, to isolate added guard work. Missing root VMTs were not cached by the older guard.
Windows QueryPerformanceCounter supplies high-resolution elapsed batch time through LuaJIT FFI;
other hosts use os.clock. This is a harness timing measurement, not an in-game CPU/GPU benchmark.
The first native case warms the native cache before plain/repeated loads; image/trusted cases
create new fake materials. Entity binding uses previously loaded objects but fresh binding
decisions. Trusted entity binding adds no native material resolution. Repeat bindings must need
no new native lookup or shader/string query while the cached objects remain live.

Output: per-case console summary and a JSON receipt (default `out/r8-compat/material-cost.json`)
containing every run, medians, reads, modeled mount probes, native resolutions and metadata-query
counts. Only the requested receipt and its parent folders are written; keep them under the
repository's ignored `out/`. No network, config, Steam, Workshop or package changes occur.

Exit 0 means all subprocesses and counters completed consistently; malformed options/missing
LuaJIT exit 2, and a subprocess failure/timeout or inconsistent counters exits nonzero. Unittest
separately runs `r8_material_cost` without delay and asserts the zero-I/O/repeated-path bounds;
wall-time thresholds are deliberately excluded from regression assertions.
