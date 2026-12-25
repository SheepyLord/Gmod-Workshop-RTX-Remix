# glass_shine_harness.lua

LuaJIT harness for the glass add-on's [`shine.lua`](../../glass/addon/lua/nlglass/shine.lua.md) with the companion's
`renderer_options.lua` and a stand-in game: nothing is told to the renderer that nobody changed, each setting reaches its option with
the right number, the rows exist and the bands are grey while the light is off. Run by
[`test_glass_shine.py`](test_glass_shine.py.md).

`luajit glass_shine_harness.lua <glass add-on lua folder> <companion lua folder>` prints `PASS` and exits 0, or fails with a Lua error.
