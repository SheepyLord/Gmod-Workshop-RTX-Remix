# lua_load_stores_harness.lua

The LuaJIT side of [`test_lua_load_stores.py`](test_lua_load_stores.py.md): runs one Lua file's main chunk among stand-ins
for Garry's Mod and prints which of the file's own functions were called meanwhile.

```powershell
luajit lua_load_stores_harness.lua <file> <client|server|menu> [other]
```

| Argument | Meaning |
|---|---|
| `<file>` | The file, already in plain Lua syntax (the test translates it) |
| `<client\|server\|menu>` | The realm: sets `CLIENT`, `SERVER` and `MENU_DLL` |
| `other` | A second look down other paths: each yes is a no, numbers are 1, no file is there |

Output, one line: `OK <line>x<times> ...`, or `STOPPED <why> | <line>x<times> ...` when the file raised an error; `<line>`
is a function's first line, `<times>` how often it was called. The exit code is 0 either way.

The stand-ins: whatever a file asks the game for can be called, indexed, reckoned with and joined to text, and answers with
another stand-in; settings and sizes answer with numbers, yes or no, or text. Files read as empty, `include` and `require`
do nothing, hooks and timers never run. A field the file starts itself with a value (`x.y = x.y or 5`) is not there yet.

It reads the one file and writes nothing.
