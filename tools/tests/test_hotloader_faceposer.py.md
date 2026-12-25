# test_hotloader_faceposer.py

Runs the [Face Poser harness](hotloader_faceposer_harness.lua.md) with LuaJIT. It uses the Lua script in the Model Hotloader
package directly. Each test has its own process, two Lua environments and a ten-second timeout.

```powershell
python tools/lib/hidden_desktop.py --require -- python -B -m unittest tools.tests.test_hotloader_faceposer
```

No game or network connection is required. The tests skip when LuaJIT is missing. The command prints the test results,
writes no files and exits with a nonzero status on failure.

The handoff cases additionally load the packaged actor, presentation and life modules. Test data and native calls remain simulated.

A confirmed snapshot watches only changed stock sliders for 120 milliseconds. If the captured value is immediately
replaced by its previous stored value in the same frame, the client can repair that channel once before the
stock tool reads the sliders. A later edit, changing targets, a replaced model, Reset or Resume cancels recovery.
The lateSliders case checks these paths, the server's next read and removal of the temporary callbacks.
