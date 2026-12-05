# hotloader_worker_lifetime.lua

This Windows LuaJIT test checks the lifetime of the server physics module across the closure of a Lua state. The Python test supplies a temporary directory containing the packaged DLL and the LuaJIT runtime under the game’s library name.

```powershell
python tools/tests/test_hotloader_active.py
```

Each child process opens a Lua state, calls `gmod13_open`, closes the module and Lua state, and releases its Windows module handle. In the `unused` case it checks that Windows unloaded the DLL. In the `activate` case it opens and closes the solver with zero actors and checks that its code remains mapped for worker threads. A successful child exits with status 0. A failed assertion identifies the lifetime check that failed.
