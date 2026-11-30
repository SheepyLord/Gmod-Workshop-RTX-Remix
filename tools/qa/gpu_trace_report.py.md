# gpu_trace_report.py

Reports GPU command time by pass from VulkanProfiler `release-2026.3.402` Chrome trace JSON. It reads existing files offline with Python 3.10+ and the standard library.

```powershell
python tools/qa/gpu_trace_report.py out/courtyard-trace.json --depth 1 --out out/courtyard-passes.json
python tools/qa/gpu_trace_report.py out/hall-trace.json --depth 1 --out out/hall-passes.json
python tools/qa/gpu_trace_report.py --compare out/courtyard-passes.json out/hall-passes.json --out out/pass-difference.json
```

## Frame and pass accounting

1. Read the layer's serialization order. `Command buffers` identifies the active Vulkan queue for events on the shared `Debug labels` track. Give every `Drawcalls` begin/end pair or complete (`X`) event the label stack of its own queue.
2. Order the starts of the `InjectRTX` debug labels by timestamp. Each marks a real rendered frame. Frame generation can add presents between those starts. Drop the first and last real frames. At least three distinct starts are required.
3. Commands inside `InjectRTX` belong to that label's frame. Outside it, a command belongs to the interval containing its **start**, including the left boundary and excluding the next frame's start. A command crossing a boundary contributes its full duration once.
4. Sum each recorded command once at the requested label depth. Depth 1 reports children of `InjectRTX` and the top-level labels elsewhere. Depth 2 uses one more label in both places. Larger positive depths work the same way. A command directly inside a parent with deeper children gets the parent's own row. Unlabelled commands get a row for their Vulkan command kind. A visible leaf label with no timed commands contributes zero.

The table gives mean calls per retained frame, median, nearest-rank p10 and p90, minimum and maximum milliseconds per frame, and the row's share of command time summed over all retained frames. Frames where the pass recorded no command count as zero in every statistic.

The JSON keeps full precision. `frames` gives the original one-based real-frame index, start timestamp in microseconds, start-to-start interval and summed command milliseconds. Each row carries aligned `frame_ms` and `frame_calls` arrays. The full path and `kind` distinguish a pass from an unlabelled command with the same name.

**Command intervals include scheduling effects and can overlap across queues.** The pass sum can differ from the elapsed frame interval in either direction. A label with zero timed commands can still enclose work the layer cannot see. These intervals do not establish how much frame time an optimization could recover.

## Options and output

| Argument | Meaning |
|---|---|
| `TRACE.json` | A VulkanProfiler trace with a `traceEvents` array. |
| `--depth N` | Label depth, default 1. |
| `--compare A.json B.json` | Compare two reports made at the same depth, matching full path and kind. Shows both medians and B minus A in milliseconds. A missing row is displayed as a dash (`null` in JSON) and contributes zero attributed time to the difference. |
| `--out FILE` | Create or replace the JSON report or comparison in an existing directory. Both modes also print a table. |

The tool reads the named inputs and writes only the optional output. Exit 0 means success, 1 means unreadable, malformed or incompatible evidence, and 2 means invalid CLI syntax. [Generated trace tests](../tests/test_gpu_trace_report.py.md)
