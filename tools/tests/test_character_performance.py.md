# test_character_performance.py

Runs the [timing harness](character_performance_harness.lua.md) and
[scene harness](character_performance_scene.lua.md) under LuaJIT. Tests PID filtering,
adapter aggregation, busiest-engine selection, missing GPU readings and process CPU calculations for
[the Windows observer](../qa/character_perf.py.md). With a mocked process and clock it also checks the
length of the window, a GPU error that belongs to one sample and a process that exits.

```powershell
tools\check.ps1 --only test_character_performance
```

The scene case includes both the older rest acknowledgement and a new selection for each action.
The Windows case reads the test process's own counters for half a second. Other systems
skip that case. A missing LuaJIT installation skips the Lua cases. No game, game data,
GPU workload, external packages or settings changes are required. The harnesses print
success markers and unittest reports the results. A failing assertion makes the check
exit nonzero.
