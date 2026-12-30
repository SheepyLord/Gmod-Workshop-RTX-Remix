# test_rtx_water_kinds.py

How RTX Water tells a pool from a lake ([ADR 0713](../../docs/decisions/0713-each-water-of-a-map-by-itself.md)): `cl_kinds.lua` runs in
[`rtx_water_kinds_harness.lua`](rtx_water_kinds_harness.lua.md) over a world of boxes, and its flags are compared with the renderer's.

`python -m unittest test_rtx_water_kinds` in `tools/tests`. Needs LuaJIT, else the scenarios are skipped. Writes nothing.
