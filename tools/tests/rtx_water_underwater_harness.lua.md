# rtx_water_underwater_harness.lua

LuaJIT harness for RTX Water's view from under the water (GitHub issue 46, [ADR 0440](../../docs/decisions/0440-rtx-waters-camera-starts-in-the-water-under-the-surface.md)).
It runs the shipped `cl_data.lua`, `cl_core.lua`, `cl_surface.lua` and `cl_native.lua` from
`packages/fixes/garrysmod/garrysmod/addons/rtx_water/lua/rtx_water` with GMod stood in (Source's contents bits, LuaJIT's
own `bit`, a frame counter, the view origin and `util.PointContents`), and a native core with `SetCameraInWater` and
`Flush` that records what it is told.

## Usage

```
luajit tools/tests/rtx_water_underwater_harness.lua <lua/rtx_water folder> <scenario>
```

| Scenario | Checks |
|---|---|
| `in_water` | A view origin in water (with solid flags beside) tells the core `true`, then flushes |
| `in_slime` | Slime counts as water |
| `out_of_water` | A view origin in air tells the core `false` |
| `once_a_frame` | Two draw hooks in one frame tell the core once and flush twice; the next frame tells it again |
| `switch_off` | `rtx_water_underwater_camera 0` tells the core `false` in the water; `1` again `true` |
| `older_core` | A core without `SetCameraInWater` (native Version 4) is only flushed |
| `core_off` | Without a running core nothing is sent |

## Output and exit codes

Prints `PASS <scenario>` and exits 0; a failed check raises a Lua error (exit 1) naming what differed. No files are
written. Run by [`test_rtx_water_underwater.py`](test_rtx_water_underwater.py.md).
