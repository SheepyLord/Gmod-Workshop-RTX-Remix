# test_server_view.py

Unit tests for the server view, `loader/client/server_view.lua`
([ADR 0356](../../docs/decisions/0356-filtered-server-lua-view-with-gamemode-exception.md),
[ADR 0364](../../docs/decisions/0364-the-server-view-is-a-live-window-on-the-game.md)): the environment a server's own
client Lua runs in on another player's server in RTX starts. Each test runs
[`server_view_harness.lua`](server_view_harness.lua.md) in LuaJIT with one scenario; skipped when LuaJIT is not
installed (on the path, or `%LOCALAPPDATA%\Programs\LuaJIT\bin\luajit.exe`).

```powershell
python -I tools\tests\test_server_view.py
```

| Test | Scenario | Checks |
|---|---|---|
| globals are live and written through, and the package names stay out | `globals` | real globals read through and later changes are seen; writes reach the real table; a package-named global is not there, while a server's own global of such a name stays readable to it and out of the real table; `_G` is the view; `rawget`/`rawset` on `_G` reach the real table; `pairs(_G)` lists the real globals without the package's; the 3D audio's module `nlaudio` is neither a global nor in `_MODULES`; the server's own metatable on its `_G` answers its undefined globals and stays in the view |
| a server hook library takes over once and the package hooks stay | `hooks` | a ULib-shaped library that imports `hook.GetTable()` and redefines the hook module in place (`module('hook')`): the import has no package entry; afterwards a stock hook runs once a frame (twice before the review) and the package's hook is kept by the new library; the server sees the stock hook and not the package's; a hook added later outside the view runs when server code calls `hook.Run`; a server `hook.Remove` reaches the one library |
| metatables and colours are the game's | `metatables` | a server's `Player` method override is the game's; colours keep their metatable and methods; `debug.getmetatable` keeps identity |
| the package functions read like C functions | `introspection` | a guard-style package function is what a server add-on draws through, reads as C to `debug.getinfo` and `jit.util.funcinfo`, cannot be dumped, and its environment can be neither changed nor read; `getfenv(1)` and `getfenv(2)` count levels as Lua does; `debug.upvaluejoin` on it fails; `debug.getinfo(1)` from server code is the server chunk |
| compiling, running and module | `compile` | a syntax error gives no chunk (the module leaves it to GMod's own `RunStringEx`) and a prepared chunk runs in the view; `RunString` runs in the view and with `handleError` false returns the error; `RunStringEx` is the view's; `CompileString` compiles and returns or raises its syntax error with no frame of the view's in the traceback; `CompileFile` compiles into the view; `module('a.b')` makes real tables |
| libraries answer without the package and take writes | `facades` | a package data file is not there; `file.Read` with the legacy boolean realm reads; `file.Find`, `concommand.GetTable`, `GetConVar`, `ConVarExists`, `engine.GetAddons` and `package.loaded` leave the package out; `render` is the game's own table and its shader check answers what RTX can draw (ADR 0367); writes into a library reach the real one |
| debug functions keep Lua's argument counts | `debug` | the user's server of 2026-12-06: a gamemode's `hook.Add` that reads `debug.traceback()` adds its hook (the view answered nil, and every `hook.Add` failed until the client was kicked for too many Lua errors); `debug.traceback()` is the traceback, `debug.traceback(nil)` nil and a table message itself, as in Lua; the coroutine forms of `traceback`, `getlocal` and `setlocal`; `getinfo` returns `func` only when asked, and a package function's fields only those asked for |
| the registry answers metatables as GMod's does | `registry` | GMod's `debug.getregistry` (its `includes/util.lua`) answers a metatable by name through `FindMetaTable`: `debug.getregistry().Player` is the `Player` metatable, one table each call, a metatable written into it is registered, `_LOADED` leaves the package's modules out and a metatable the package registered under its own name is not there (the view's copy of GMod's table was empty: CW 2.0's weapon bases failed on the user's server and the client was kicked) |
| a key the server names takes the player's own bind | `keys` | the user's request of 2026-12-06 (ADR 0368): on a key the server's Lua names (`KEY_P`, `KEY_F3`, later `MOUSE_4`), a command the game does not have, the package's own command, a bind with one such command, and an alias of a missing command or one that loops give way (the hook answers true); GMod's controls and their release, chat with a quoted semicolon, slots, the F-key menus, a setting, the server's own command and an alias of a control run; on a key the server does not name, without a key code, or for an enum bound such as `KEY_COUNT`, nothing changes; the server's `hook.GetTable()` does not list the hook |
| a kept upvalue table is the live one | `panels` | DLib's way with vgui: the panel table taken from `vgui.GetControlTable`'s upvalue is the game's, so a class registered after it was taken is in it, a class written into it is the game's, and each read gives the same table (a copy left DLib without the game's derma controls in the live check of 2026-12-06) |

**Exit codes:** unittest's. **Side effects:** none.

Since the review of 2026-12-07 ([ADR 0370](../../docs/decisions/0370-the-server-view-answers-files-and-runstring-as-the-game-does.md)):
`compile` also checks that `RunString` with error handling on reports a runtime and a syntax error once, with the
chunk's stack and no frame of the view's, runs the chunk up to its error and returns nothing; `hooks` that a table
a server's script kept from `hook.GetTable()` before the package hooked that event never shows the package's hook;
`facades` that `file.Find` keeps a folder called `native` inside another folder and leaves the packages' `native`
out at the game's root; `globals` that `package.loaded._G` and the registry's `_LOADED._G` are the view and a
facaded library's entry is its facade.
