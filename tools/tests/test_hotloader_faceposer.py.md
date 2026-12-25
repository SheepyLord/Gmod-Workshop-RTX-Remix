# test_hotloader_faceposer.py

Runs the [Face Poser harness](hotloader_faceposer_harness.lua.md) with LuaJIT. It uses the Lua script in the Model Hotloader
package directly. Each test has its own process, two Lua environments and a ten-second timeout.

```powershell
python tools/lib/hidden_desktop.py --require -- python -B -m unittest tools.tests.test_hotloader_faceposer
```

No game or network connection is required. The tests skip when LuaJIT is missing. The command prints the test results,
writes no files and exits with a nonzero status on failure.

The handoff cases additionally load the packaged actor, presentation and life modules. Test data and native calls remain simulated.

A confirmed snapshot watches only changed stock sliders for 250 milliseconds. The initial commands can
finish several frames apart. If a captured value reverts to the stored pose during that batch, the client can
repair the channel once before the stock tool reads it. Mouse and keyboard edits, other values, changing
targets, a replaced model, Reset and Resume cancel recovery. The lateSliders test also checks that the
temporary callbacks are removed.
