# test_edit_bones.py

Edit Bones says why it could not start ([ADR 0383](../../docs/decisions/0383-edit-bones-says-why-it-could-not-start.md)):
the companion's [nativeloader_edit_bones.lua](../../companion/nativeloader/lua/autorun/server/nativeloader_edit_bones.lua.md).

```powershell
python -I -m pytest tools\tests\test_edit_bones.py -q
```

| Test | What |
|---|---|
| `EditBonesSourceTests` | The render guard lists the file as the package's own; it runs only in the server realm of an RTX start; each of its three lines has a translation in every `companion/i18n/<language>.po` with the same `%d`/`%s` in the same order |
| `EditBonesTests` | One test per scenario of [edit_bones_harness.lua](edit_bones_harness.lua.md) under LuaJIT |

Reads only repository files; no game or network. A missing LuaJIT skips `EditBonesTests` (reported). A failed harness
assertion fails its test with the harness's message.
