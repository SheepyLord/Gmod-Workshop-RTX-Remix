# test_hotloader_faceposer.py

Runs the [Face Poser harness](hotloader_faceposer_harness.lua.md) with LuaJIT. It uses the Lua script in the Model Hotloader
package directly. Each test has its own process, two Lua environments and a ten-second timeout.

```powershell
python tools/lib/hidden_desktop.py --require -- python -B -m unittest tools.tests.test_hotloader_faceposer
```

No game or network connection is required. The tests skip when LuaJIT is missing. The command prints the test results,
writes no files and exits with a nonzero status on failure.

The handoff cases additionally load the packaged actor, presentation and life modules. Test data and native calls remain simulated.
