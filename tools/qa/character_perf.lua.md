# character_perf.lua

Both event receivers contribute their actual bit counts, including the
opt-in actor counter on newer builds. The older receiver is measured alone
when the server does not offer tagged events.

Measure one real-time interval in each realm of an isolated single-player test copy.
Use the [GMod MCP host](../gmod_mcp/README.md) on the hidden desktop. The host owns the primary
checkout's PoC lock. Run this script once with `gmod_lua` in each realm. Do not install it as an add-on.
The [scene fixture](character_perf_scene.lua.md) is optional.

## Run

1. Save the package and overlay hashes, branch, build, map, scene, settings and model IDs. Use
   `return NLCharacterPerf.settings()` and `return NLCharacterPerf.snapshot()` in each realm.
2. Get `return SysTime()` on the server. Add the warm-up in seconds to that value. Pass the same
   future timestamp in both realms, for example `return NLCharacterPerf.begin(15, 1234.5)`.
   Duration accepts 1 to 300 seconds. In single-player both realms use the same process clock.
3. Keep console traffic, photos, video capture and builds out of the window. Collect
   [process counters](character_perf.py.md) separately using the PID from `gmod_start`.
4. After the interval call `return NLCharacterPerf.result()` in each realm. Wait if `pending` is true.
   Keep the two returned records and the process samples under `out`. Repeat with the same warmed
   scene, alternating the order of builds. Compare scenes only at the same resolution, view, tick
   interval, focus, renderer, upscaling, frame generation, settings and content readiness.
5. Call `NLCharacterPerf.close()` in both realms, including after an error. For a map change close
   first and load the probes on the new map. There is no process exit code. A Lua error or missing
   intervals invalidate that run.

## Reading a window

- `interval` has the count, mean, median, p95, p99, maximum and counts above 33⅓ and 50 ms.
  Quantiles use the nearest rank. `hz` divides the count by elapsed seconds.
- The client counts one `PostRender` per frame ID. Generated pictures are excluded. `draw` measures
  wall time between the matching `PreRender` and `PostRender` callbacks. This span can include waits
  and omits presentation. Neither interval measures GPU command time. Use a separate GPU capture
  for that. The upscaling readback includes `frame_generation` when the runtime publishes it.
- The server measures time between `Tick` callbacks and the duration of the existing Active Ragdoll
  tick handler when present. These clocks cannot isolate all server simulation work. `gaps` counts
  missing sequence numbers. `lateIntervals` counts tick gaps longer than 1.5 nominal ticks.
  `tickDebt` estimates how many ticks short of real time the window finished, assuming normal
  timescale. Catch-up, deliberate time scaling, and missing callbacks can give different results.
- `luaFirstKiB` and `luaLastKiB` are heap readings. Their difference includes allocations by this
  probe and may be negative after a collection. Life message counts, payload bits and decoded
  events cover only the client's named Life receiver. Replication traffic, headers, retransmissions
  and engine sounds are outside the measurement.
- `snapshot` reads actors, hooks, timers, active bodies, voices, braces, burden records, wet marks,
  water and fluid counters where available. Presented models had a recent pose submitted. Check
  visibility separately. The constraint count covers `phys_constraint*` entities. Compare an
  empty map with the same view after cleanup and a full idle interval. Server seeds come from
  the current actor binding. A retained burden record with an invalid entity or no live load is
  counted separately from actual loads. The client reads [Remix allocator counters](../../companion/nativeloader/lua/autorun/client/nativeloader_vram.lua.md)
  outside the timed interval. Never add those counters to the operating system's dedicated usage.
- Set the optional third argument of `begin` to `true` only in a separate diagnostic pass to count
  Lua calls through `util.TraceLine` and `util.TraceHull`. Cached functions and native traces are
  outside these counts. Keep the option off for frame comparisons.

The probe stores arrays in memory during the window and sorts them on request. Its temporary
hooks and wrappers are removed at the end or on close. A function removed or replaced by another
component stays that way. The script writes no files or settings. See
[the synthetic checks](../tests/test_character_performance.py.md).
