# hotloader_wetness_harness.lua

LuaJIT harness: how the player's settings for wet things (RTX Water's page: strength, seconds until dry, the large switch) reach the
Model Hotloader's characters. Runs the shipped `mmdhl/secondary_water.lua` for six characters at 60 frames a second with a stand-in
game, RTX Water and binary module. Run by [`test_hotloader_wetness.py`](test_hotloader_wetness.py.md).

`luajit hotloader_wetness_harness.lua <mmdhl folder> <scenario>` prints `PASS <scenario>` and exits 0, or fails with a Lua error.
Scenarios: `told` (once for everybody, at each change, never a number the module refuses), `off` (no question to the water is left;
hair that floats still has its height), `older` (a module from before `WetSettings`), `alone` (without RTX Water: as made; a renderer
that shows nothing wet), `touch` (a splash or the rain reaches her: passed on as said, to nobody else, and not while wetness is off),
`none` (a module that knows no water).

Reads only its source folder.
