# test_verified_map_reader.py

Runs [the LuaJIT harness](verified_map_reader_harness.lua.md) against the client entry point of the RTX fixes.
From the repository root, run `python tools/lib/hidden_desktop.py -- python tools/tests/test_verified_map_reader.py`.
The suite skips the test when LuaJIT is absent. The test reads the shipped files without starting the game.
It prints a unittest result and exits 0 on success, nonzero on failure.

The driver also reads the fixes part index and supplies the exact client and shared dependency list to the host test.
