# test_arc9_camos.py

[ADR 0387](../../docs/decisions/0387-arc9-camos-detail-kept-off-under-rtx.md): unit tests of the RTX fixes' ARC9 camo
patch as the package ships it (`packages/fixes/.../remixbinary/lua/patcher/addons/cl_arc9_camos.lua`). `ARC9CamoTests`
runs [`arc9_camos_harness.lua`](arc9_camos_harness.lua.md) under LuaJIT, one scenario per test (skipped without LuaJIT):
the fault itself with the guard off (ARC9's camo proxy sets `$detail` at every draw, whether the material was computed
with it or without it), the guard keeping `$detail` off after every bind and computing the material again once, a
material computed while the camo was set, ARC9's advanced camo proxy, materials loaded after the patch, ARC9 adding its
proxies again, the two settings, other proxies left alone, ARC9's errors passed on, and the patch waiting while ARC9 is
missing.

Usage: `python -I -m unittest discover -s tools\tests -p test_arc9_camos.py` (or the whole suite through
`tools\test.ps1`). No side effects; exit status is unittest's.
