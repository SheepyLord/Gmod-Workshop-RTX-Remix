# test_packed_compile.py

Unit tests for the packed-Lua compiler bridge, `loader/client/packed_compile.lua`
([ADR 0358](../../docs/decisions/0358-reviewed-packed-lua-startup.md),
[ADR 0363](../../docs/decisions/0363-the-server-view-stands-aside-instead-of-disconnecting.md)), without a game: each
test runs [`packed_compile_harness.lua`](packed_compile_harness.lua.md) in LuaJIT with one scenario. They are skipped
when LuaJIT is not installed (on the path, or `%LOCALAPPDATA%\Programs\LuaJIT\bin\luajit.exe`).

```powershell
python -I tools\tests\test_packed_compile.py
```

| Test | Checks |
|---|---|
| pinned stock bytes keep the real realm | scenario `stock` |
| server chunks enter the view | scenario `view` |
| a chunk before the view compiles as without it and the view stands aside | scenario `no_view`: compiled and run in the real realm, the module told once |
| syntax errors and other call shapes get CompileString's own answer | scenarios `syntax_error` and `odd_arguments` |

**Exit codes:** unittest's. **Side effects:** none.
