# test_character_loads.py

Runs [character_loads.lua](character_loads.lua.md) against the packaged Lua source with LuaJIT.
The fixtures provide friction snapshots, body poses, contact windows and controller states.
The test checks termination and the completion markers for loads, pairs and driven arms.
The [Life](character_loads_life.lua.md) and [Active](character_loads_active.lua.md) scenarios
also exercise a passive body with no cached viewer and loaded NPC carriers through the integrated character-state harnesses.
They use the same simulated clock and actor identity throughout the handoff. The capacity case
replaces twelve light contacts immediately before the NPC could recover.

```powershell
python tools/lib/hidden_desktop.py -- python -m unittest discover -s tools/tests -p test_character_loads.py
```

Reads the adjacent Lua fixture and the Model Hotloader. No game or package build is needed.
Writes only test output. Exit 0 on success, nonzero on failure. Skips if LuaJIT is unavailable.
