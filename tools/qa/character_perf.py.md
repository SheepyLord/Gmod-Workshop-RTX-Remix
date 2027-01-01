# character_perf.py

Read counters for one process while the [character timing probe](character_perf.lua.md)
runs on a test copy. Use Windows and the PID returned by the session host. Start the observer
during warm-up and leave time at the end to cover the last frame.

```powershell
python tools/lib/hidden_desktop.py --require -- python -B tools/qa/character_perf.py <pid> --seconds 22 --interval 0.5 --engines
```

The default duration is 20 seconds and the default sample spacing is half a second. The last
sample falls on the end of the duration, also when it is no multiple of the spacing.
Duration accepts 0.5 to 600 seconds and spacing accepts 0.25 to 5 seconds. Standard output
is one JSON object with a PID, raw rows and a summary. Save it in the run's ignored evidence
directory. A complete sample contains the following fields.

| Field | Units and scope |
| --- | --- |
| `at`, `elapsed` | UTC Unix seconds and monotonic seconds from the observation's start |
| `cpu` | Cumulative process user plus kernel seconds |
| `private`, `workingSet` | Private commit and resident working set in bytes |
| `dedicated` | Windows GPU Process Memory Dedicated Usage in bytes, summed over this PID's valid adapter instances |
| `gpuError` | Reason this sample has no dedicated reading, if any. Missing values remain null |

Optional `--engines` adds `busyPercent` and `engine`. The first row primes the rate counter.
Subsequent rows use the busiest GPU engine for this PID across adapters, following
[Microsoft's process view](https://devblogs.microsoft.com/directx/gpus-in-the-task-manager/).
Omit the first row of any trimmed window when summarizing these rates, as it includes work
before the first retained timestamp. Engine occupancy gives context for the frame intervals.
GPU frame time needs a separate trace.

The summary covers the whole observation. For matched comparisons keep only the samples inside
both Lua windows. To align the clocks, bracket a `SysTime()` request with two host UTC readings.
Estimate the offset from their midpoint and trim half the request's duration from each edge.
Use the first and last retained samples for CPU seconds divided by elapsed seconds. The result
counts equivalent fully busy logical cores across all server, client, rendering and other process
threads. Memory summaries are in MiB. The dedicated counter excludes other processes. It does
not identify individual render passes or explain residency.

The observer opens a limited-query process handle and a performance counter query. It makes no
game calls, configuration changes or disk writes. Exit 0 means the samples were returned,
1 means the process could not be observed or exited, and 2 means invalid arguments or an
unsupported platform. A missing GPU counter alone leaves CPU and RAM measurements usable.
