# test_hotloader_hands.py

Unit tests of the Model Hotloader's physical fingers (`packages/model-hotloader/mmd_hotloader/lua/mmdhl/hands.lua`,
[docs/handover/physical-fingers-plan.md](../../docs/handover/physical-fingers-plan.md)): each test runs one scenario of
[hotloader_hands_harness.lua](hotloader_hands_harness.lua.md) under LuaJIT.

```powershell
python tools\tests\test_hotloader_hands.py
```

- **Inputs:** `hands.lua`; LuaJIT from `PATH` or `%LOCALAPPDATA%\Programs\LuaJIT\bin\luajit.exe`.
- **Outputs:** none; the harness stands in for the game and the natives in memory.
- **Skips** every test when LuaJIT is not installed.
- **Exit codes:** unittest's (0 when every test passes).

The tests: nothing hooked and no native call while the switch, the joints or the player's quality is off, the map read
once when it goes on and every ragdoll let go when it goes off; the nearest ragdolls within the player's range, at most
their count, the next one taken when one leaves; the Dynamic Active Ragdoll's hand states as passive or held hands; a
ragdoll whose hands cannot be built asked once, an instance that changes let go; models read for their meshes one at a
time with Source's triangles turned; what a hand may rest on; palm-sized hands at spawn only with the joints and the
switch on, for ragdolls. The C++ side (the solver, the hand model, the map reader) has its own tests in the natives'
source (`tests/hands_*_tests.cpp`).
