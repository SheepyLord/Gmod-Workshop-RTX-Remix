# character_loads_active.lua

[The load test](test_character_loads.py.md) inserts this scenario after the retained NPC helpers
in the [active harness](hotloader_active_harness.lua.md). Use that Python entry point on a hidden
desktop. The fixture adds a 200 kg contact one simulation tick after a clear sample. It checks
both controller settings, release after removal of the load, and cleanup when an unregistered
carrier disappears. It exercises only the simulated server and generated actors. It writes no
files. A failed check raises a Lua error and the harness exits nonzero.
