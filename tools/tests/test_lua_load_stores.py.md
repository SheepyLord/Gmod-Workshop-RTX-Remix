# test_lua_load_stores.py

A function that also runs while its file loads never puts a new table, string or function into a local of that file. The
rule holds for all Lua of the RTX package: the companion, the glass, fire and smoke, the load accelerator, VR and every part in `packages/`.

Why: Garry's Mod's LuaJIT (2.1.0-beta3) compiles such a store without telling the collector while the file still runs, and
keeps using what it compiled ([LuaJIT issue 1085](https://github.com/LuaJIT/LuaJIT/issues/1085)). It counts hot code in 64
shared cells, so a single call while the file loads can be the one that gets compiled. Later the collector frees a table the
local still holds, and the game ends in `lua_shared.dll`. That was a crash of the Model Hotloader's library on 2026-12-23,
about one map start in ninety.

What to do instead: keep the value in a field of a table (`held.rows = {}`), or empty and fill the table in place.

```powershell
cd tools
python -m unittest discover -s tests -p "test_lua_load_stores.py" -v
```

`tools\test.ps1` runs it. Needs LuaJIT (skipped without it), no game and no network; about ten seconds.

| Test | What it checks |
|---|---|
| `test_no_function_that_runs_while_its_file_loads_replaces_a_local_of_it` | No file breaks the rule. A failure names the file, the local and the function's line. `KNOWN` holds the places that are harmless, each with its reason |
| `test_every_main_chunk_runs_among_the_stand_ins` | The harness runs each file with such stores to its end, so that none drops out unseen. `NOT_RUN` can name exceptions; there are none |
| `test_the_check_finds_the_fault` | Small files with the fault (the crash's own form among them) are found, and safe forms are not |

How it works:

1. The file's text is translated from Garry's Mod's Lua (`!`, `!=`, `&&`, `||`, `//`, `/* */`, `continue`) line for line.
2. LuaJIT compiles it, and the test reads the stores into the file's own locals from the bytecode (`USETV`), so it is exact
   about which variable is meant. Numbers, yes or no, nil and functions made on the spot do not count.
3. [`lua_load_stores_harness.lua`](lua_load_stores_harness.lua.md) runs the main chunk among stand-ins for the game and
   reports which of the file's functions were called: as client and as server (files under `menu/`: in the menu), each twice
   with opposite answers.

Limits: a run takes one path at a time, so a call that needs a certain setting or file can be missed. Locals of a function
that is still running (a window being built, a long coroutine) and an including file's locals are not covered.

Inputs: the Lua files and the harness. Outputs: temporary files under `out/tmp`, removed. Exit code 0 when all tests pass.

The allowed module reference belongs to the server controller in sv_active.lua.
