# rtx_water_kinds_harness.lua

Runs RTX Water's `cl_surface.lua` and `cl_kinds.lua` with a stand-in game: a world of boxes with materials, traces against them, the files
that a player's choice is kept in, and the option that the renderer gets. Used by [`test_rtx_water_kinds.py`](test_rtx_water_kinds.py.md).

`luajit rtx_water_kinds_harness.lua <rtx_water lua folder> <scenario>` prints `PASS <scenario>` and exits 0, or stops with an error.
It reads the two files and writes nothing.

| Scenario | What |
|---|---|
| `kinds` | a tiled pool, a lake on terrain, a flooded cellar, a river between rocks and a fountain, and the text the renderer gets |
| `unsure` | signs that disagree, or none: the water is calm |
| `sea` | water without ground and shore, and one whose material is called an ocean |
| `bodies` | faces that touch are one body, a wall or another height makes two |
| `words` | the player's word before the map's, and what is kept of it |
| `seen` | the water in the middle of the view, and a wall before it |
| `switch` | "Pools stay calm" off; nothing is told while Source draws |
| `skybox` | water that the map's `sky_camera` sees from near by does not count |
| `spread` | 300 waters: spread over frames, a bounded number of traces, no hook left |
