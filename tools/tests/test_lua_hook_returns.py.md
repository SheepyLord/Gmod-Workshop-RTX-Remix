# test_lua_hook_returns.py

`NativeLoaderSkyOwner` asks an add-on for the name of its sky. A guest
with a local Modern House add-on can answer this question.

`RTXWater_HitTaken` is a query for an already played body splash.
The positive answer from `life_sound.lua` keeps that exact contact from
playing twice. The separate `RTXWater_Sounded` notification returns nothing.

No hook of ours returns a value by accident. The first hook that returns anything but nil ends the call: no other add-on's hook
for that event runs after it, and neither does the gamemode's own function. A listing of the Model Hotloader did that to
`InitPostEntity` in development on 2026-12-23, through a harmless looking `return rows()`.

What to do instead: end the hook without a value (`rows() return`), unless the event asks for an answer.

```powershell
cd tools
python -m unittest discover -s tests -p "test_lua_hook_returns.py" -v
```

`tools\test.ps1` runs it. Needs LuaJIT (skipped without it), no game and no network; about eight seconds.

| Test | What it checks |
|---|---|
| `test_no_hook_returns_a_value_by_accident` | Every `hook.Add`, and every call of ours that hands on an event's name and a function. A failure names the file, the event and the returning lines |
| `test_every_file_is_read` | LuaJIT reads every file, and the hooks are found |
| `test_the_known_ones_are_still_there` | `KNOWN` names nothing that is gone |
| `test_the_check_finds_the_fault` | Small files with the fault (the listing's own form among them) are found, and hooks that are fine are not |

How it works: [`lua_bytecode.py`](lua_bytecode.py.md) reads each file's bytecode. A hook's returns are looked at on every path, and
what it hands on with `return other()` is followed into the functions of the same file; what another file gives counts as a value.

- `MEANT` lists the game's events whose answer is read (`CalcView`, `PlayerBindPress`, ...): hooks may return there.
- `TOLD` lists events that only tell something, so that hooks registered through a helper are seen.
- `KNOWN` holds the hooks that answer on purpose, nearly all our own questions, each with its reason.

Limit: whether a returned value can be nil in every case is not known, so a hook that hands on such a value is named too.

Outputs: temporary files under `out/tmp`, removed. Exit code 0 when all tests pass.
