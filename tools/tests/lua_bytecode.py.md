# lua_bytecode.py

Helper of tests that look for one kind of mistake in all Lua of the RTX package. It reads what LuaJIT makes of each file, so a
test knows exactly which variable, which function and which value is meant, on every path. No file is run.

| Name | What it gives |
|---|---|
| `lua_files()` | the package's Lua files: the companion, the glass, the load accelerator, VR and every part in `packages/` |
| `read(paths)` | each file as a `File`, the files LuaJIT refuses with its reason, and whether a call's arguments start one register later |
| `plain(text)` | Garry's Mod's additions to the syntax (`!`, `!=`, `&&`, `||`, `//`, `/* */`, `continue`) taken out, line for line |
| `File` | all functions of a file, their code, constants, lines, locals and outer locals; `owner()` finds whose local an outer one is |
| `follow(file, function)` | walks a function and says what every register holds: a function, a variable, a field, a global, a text or nil |
| `Functions(file)` | which functions a value can be: exact for local functions, by name for fields and globals |

Users: [`test_lua_hook_returns.py`](test_lua_hook_returns.py.md) and [`test_lua_open_locals.py`](test_lua_open_locals.py.md).

Limits: a register is followed in the order of the code, not along its jumps, so a value fetched before a jump can be unknown.
Fields are told apart by name alone, not by their table. The dump format is LuaJIT 2.1's.

Needs LuaJIT (`luajit` on the `PATH`, or `%LOCALAPPDATA%\Programs\LuaJIT\bin`). Writes temporary files under `out/tmp` and
removes them. No game, no network.
