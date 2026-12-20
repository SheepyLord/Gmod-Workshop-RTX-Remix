# hotloader_player_parts_harness.lua

The LuaJIT side of [test_hotloader_player_parts.py](test_hotloader_player_parts.py.md) (GitHub issue 47,
[ADR 0438](../../docs/decisions/0438-a-player-model-keeps-its-body-group-preset.md)): stubs the parts of Garry's Mod
the Model Hotloader's `materials.lua`, `actors.lua` and `bodygroups.lua` use (hooks, `timer.Simple` run by the
scenario, net messages read from a queue and recorded when sent, an Entity metatable the files wrap as they wrap the
game's, a player entity with its bodygroups, networked values and userinfo), then runs one scenario.

```powershell
luajit tools\tests\hotloader_player_parts_harness.lua <scenario> packages\model-hotloader\mmd_hotloader\lua\mmdhl <slices file>
```

The slices file holds a `-- slice place` ... `-- end place` block: the library panel's `PANEL:Place` from `ui.lua`.

The character has 40 parts (the engine holds 31 of them, the rest are networked by index) and part 3 authored hidden;
the preset hides parts 2 and 35 and shows part 3.

Scenarios: `sweep` and `pace` (the server realm: `materials.lua` and `actors.lua`), `client` (`bodygroups.lua` and
`actors.lua` as the client) and `panel` (`bodygroups.lua` and the panel slice).

**Output:** `PASS <scenario>`, exit 0; a failed check raises `FAIL <scenario>: <why>` (exit 1).
**Writes:** nothing on disk.
