# character_loads_life.lua

[The load test](test_character_loads.py.md) combines this fixture with the ordinary
[Life harness](hotloader_life_harness.lua.md) and its character-state helpers. Run that
Python test on a hidden desktop. The fixture marks an NPC as fainted, places a 200 kg
load on its retained carrier and advances the simulated clock. Checks cover impact reports,
quiet placement, a last-moment obstruction outside spectator range, replacing a full set of
light contacts at the faint deadline, compression, bounded
maintenance, quiet loading before the first passive mind update, no scans at rest or out of range,
release, actor removal and shutdown of the last Life timer. No game or disk writes. Failed checks raise a Lua
error and the harness exits nonzero.
