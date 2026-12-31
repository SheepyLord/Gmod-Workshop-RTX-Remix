# test_character_impact.py

Run from the repository root on a hidden desktop.

```powershell
python tools/lib/hidden_desktop.py -- python -m unittest discover -s tools/tests -p test_character_impact.py
```

The tests run [generated landing scenes](character_impact.lua.md) under LuaJIT.
They verify relative point motion, rotation, a slope, material and mass effects,
the damage curve, host settings, multiple simultaneous contacts, genuine
bounces, throws, changes of ownership, vetoes, concurrent weapon damage,
handling and cleanup. The cases cover a retained NPC after disabling active
control and a single head decision after repeated contacts. Twenty characters
land in the same simulated step.
The server cases also check a pending impact, expiry of a trunk follow-through,
release followed by a fresh grip, and a same-life carrier transfer. These
cases require the matching Life server entry points.
The runner sends the fixture to LuaJIT in memory. It uses no game data and
changes no game configuration. The test process exits zero on success and
nonzero on failure. Without LuaJIT the cases are skipped.
