# test_mmd_ground.py

The Advanced MMD Animation Player keeps the feet on the ground
([ADR 0463](../../docs/decisions/0463-dances-keep-the-feet-on-the-ground.md)): the character motion importer's
`sh_ground.lua`, and its two settings.

```powershell
python -I -m pytest tools\tests\test_mmd_ground.py -q
```

| Test | What |
|---|---|
| `GroundTests` | One test per scenario of [mmd_ground_harness.lua](mmd_ground_harness.lua.md): standing, knee bends, tiptoe, jumps, small rises, sitting, kneeling, lying, scene cuts, stages, bodies of other sizes, high heels, the motion's own body and motions made on another, where the soles are, slices, the message, no body, the engine's skeleton, the settings, the server's and the client's writer through a whole dance, and the imported camera round dancers of other sizes |
| `GroundSettingsTests` | The autorun sends and includes the file and registers its network message; the tool's page has the checkbox and the slider, with their defaults; nothing uses the old `pelvis_z_offset` setting; the four texts are in all nine catalogs, translated |

Reads only repository files; no game or network. A missing LuaJIT skips the LuaJIT tests (reported). A failed harness
assertion fails its test with the harness's message.
