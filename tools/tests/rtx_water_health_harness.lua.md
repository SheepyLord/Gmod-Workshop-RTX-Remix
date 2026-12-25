# rtx_water_health_harness.lua

The LuaJIT harness of [`test_rtx_water_health.py`](test_rtx_water_health.py.md) (GitHub issue 46,
[ADR 0429](../../docs/decisions/0429-rtx-water-keeps-the-maps-water-faces-undrawn.md)). It runs RTX Water's shipped
`cl_data.lua` and `cl_core.lua` with GMod stood in, LuaJIT's own `bit` library as GMod's: convars, timers and console
commands (kept, so a scenario can fire the maintenance timer or run `rtx_water_status`), materials with their `$flags`
and textures, a texture's loaded size, files by search path (`GAME`, `MOD`, a Workshop add-on's title), the data
folder, `engine.GetAddons()`, and the RTX fixes' `RemixMaterial.SetHashCategory`, which a scenario can make refuse or
raise. The surface, ripples, splashes and the native core are stubs; the console is what `MsgC` was given.

```powershell
luajit tools\tests\rtx_water_health_harness.lua packages\fixes\garrysmod\garrysmod\addons\rtx_water\lua\rtx_water faces
luajit tools\tests\rtx_water_health_harness.lua <lua\rtx_water> crc <folder of the unpacked tag VTFs>
```

| Scenario | Checks |
|---|---|
| `crc` | `RTXWater.crc32` is zlib's CRC-32 (the check value of `123456789`, and 0 for nothing) and each of the 19 tag files hashes to the CRC `cl_data.lua` records |
| `tags_ok` | The package's tag files: `W.CheckTags` passes, no problem, nothing on the console |
| `tags_copy` | An old copy of the hide tag (no NOLOD) that loads at 8x8: named with its CRC, the package's and its size; the copies found: a loose folder under `garrysmod/addons` and a mounted Workshop add-on, not the package's own `rtx_water` folder or an add-on that is not mounted; then a loose copy in `garrysmod/` itself; the panel's problem `tags` |
| `faces` | (Calm by default.) While RTX Water draws the water the map's world water materials carry the hide tag and the no-draw flag beside the translucent one, water on a brush entity the water tag and no no-draw flag; `rtx_water_status` counts the faces not drawn; the maintenance timer puts a lost flag back; with `rtx_water_mesh 0` the flag comes off, except on a material that had its own; stopping puts every flag and texture back |
| `categories` | Categories Remix refused: not taken as set, the reason kept, one console line, the panel's problem `categories`; the maintenance timer tries again, says when they are set ("after 3 tries") and then stops asking |
| `categories_error` | A category call that raises (the Remix API not initialised) is a refusal with its message |
| `recover` | At the next map's start, even with RTX Water off there, water materials an earlier map left hidden are put back, also one that kept only the no-draw flag after another add-on bound other textures to it; a material's own no-draw flag stays |
| `calm` | Auto resolves to Calm without a map profile ([ADR 0430](../../docs/decisions/0430-rtx-water-is-calm-by-default.md)), gm_construct's built-in profile names only its lake (calm), a map add-on's profile with waves and then the player's own choice still win, and the setting's default stays Auto |
| `scattering` | How much light the water throws back (`rtx.gmod.water.scattering`): by the water's type, the same for every look of one's own, written once a change; and the page's slider for the light in it (`rtx.gmod.water.lightInWater`): written when it leaves 100 and when it comes back, so that the same slider in Remix's own menu holds otherwise |

**Arguments:** the `lua/rtx_water` folder, a scenario, and for `crc`, `tags_ok` and `tags_copy` the folder of the
unpacked tag VTFs (`<name>.vtf`). **Output:** `PASS <scenario>`; an error and a non-zero exit otherwise.
**Writes:** nothing.
