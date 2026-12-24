# test_lua_open_locals.py

A function that runs while the owner of an outer local still runs, and again later, puts no new table or text into that local.
The owner is the file while it loads, or a function: a window being built, a long coroutine.

Why: Garry's Mod's LuaJIT compiles such a store without telling the garbage collector, and keeps using it after the owner has
ended ([LuaJIT issue 1085](https://github.com/LuaJIT/LuaJIT/issues/1085)). The collector can then free what the local still
holds, and the game ends in `lua_shared.dll` ([ADR 0521](../../docs/decisions/0521-code-compiled-while-loading-is-thrown-away-once.md)).
What to do instead: keep the value in a field of a table, or empty and fill the table in place.

```powershell
cd tools
python -m unittest discover -s tests -p "test_lua_open_locals.py" -v
```

`tools\test.ps1` runs it. Needs LuaJIT (skipped without it), no game and no network; about eight seconds.

It goes with [`test_lua_load_stores.py`](test_lua_load_stores.py.md), which runs each file's main chunk among stand-ins:

| | `test_lua_load_stores.py` | this test |
|---|---|---|
| Whose locals | the file's | the file's and every function's |
| What runs meanwhile | seen, on the paths a run takes | followed through the calls, on every path |
| A call at load that needs a setting | can be missed | seen |
| Can be wrong by | missing one | naming one too many: fields are told apart by name alone |

| Test | What it checks |
|---|---|
| `test_no_new_place` | No place beyond `KNOWN`. A failure names the file, the local and the storing lines |
| `test_every_file_is_read` | LuaJIT reads every file |
| `test_the_known_ones_are_still_there` | `KNOWN` names nothing that is gone |
| `test_the_check_finds_the_fault` | Small files with the fault are found (the library's list of the crash of 2026-12-23 among them), and safe forms are not |

`KNOWN` holds each place that stays, with its reason. Most are harmless (a number, a value held elsewhere). Those marked as the
window that owns it are the real thing: rare, only while the window is open, and not changed for it alone.

Limits: hooks and callbacks the game calls at once while a file loads are not followed, only `pcall`, `table.sort` and the like.

Outputs: temporary files under `out/tmp`, removed. Exit code 0 when all tests pass.
