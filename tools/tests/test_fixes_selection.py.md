# test_fixes_selection.py

From `tools`, run `python -m unittest discover -s tests -p test_fixes_selection.py -v`. It runs the [LuaJIT harness](fixes_selection_harness.lua.md) using the same interpreter discovery as the leftovers tests. An unavailable LuaJIT skips the run. Exit zero indicates a pass or skip. The test uses the shipped Lua files without a game or native module.

The mock filesystem supplies the classic or X DLL location independently of the branch string, including the observed public-game value. The test checks the retry, the single diagnostic on two mismatches and the error that reaches the caller. A source check also covers all three packaged native entry points and rejects renewed use of Lua’s branch identifier there.
