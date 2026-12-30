# fluid_harness.lua

LuaJIT harness for the add-on of fire and smoke ([`fluid/addon/lua`](../../fluid/README.md)): all of its files as they ship, with the companion's `renderer_options.lua`, in a game that is hardly there. Time goes by in frames of 1/64 s; entities have
the variables that a server would send; the ground is a plane; the module is a table that checks and writes down what it is told, and keeps what the renderer would know now.

`luajit fluid_harness.lua <repository root> <scenario>` prints `PASS <scenario>` and exits 0, or fails with a Lua error that says what was expected.

| Scenario | What |
|---|---|
| `rest` | a map without fire: nothing with each frame, no timer, nobody asked |
| `fire`, `dormant` | an `env_fire`: how often it is told, its size, out and on, its end, out of sight, unknown variables |
| `foreign` | a map full of particle systems that are nothing of ours: asked once, then let go; one whose name comes later is met |
| `spread` | 70 fires: at most eight are asked in one picture, each once a second |
| `paused` | single-player's menu: the game stands still and the renderer goes on |
| `burning` | things, people, ragdolls, oneself |
| `kinds` | every other entity, and particle systems by name |
| `many` | a hundred fires, thirty burning people |
| `explosions`, `blind` | the engine's and add-ons', twice the same, ground, wall, air, metal, water, flags, puffs; a client that is not recognised |
| `pictures` | which of the game's pictures are left out, and for how long |
| `switches`, `renderer`, `late`, `source_start`, `map`, `reload` | each switch, Vanilla (Source), a renderer that refuses at first, a clean-up, the end, a second load |
| `missing`, `broken`, `old_renderer` | no module, one that does not load, a renderer that cannot |
| `bodies` | who moves: people, a crate, a ragdoll, a crowd |
| `options`, `no_report`, `page`, `no_companion`, `server` | the renderer's options, the tier, the page and its words, the part alone, a server |

Run by [`test_fluid_addon.py`](test_fluid_addon.py.md).
