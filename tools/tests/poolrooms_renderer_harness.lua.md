# poolrooms_renderer_harness.lua

The LuaJIT harness of [test_poolrooms_renderer.py](test_poolrooms_renderer.py.md): the shipped scripts of the
gm_poolrooms remaster, from its autorun on, with GMod stood in. Hooks and timers run on a clock of its own. Materials have
what their `.vmt` says and what is loaded; a switch loads all of them anew, as the engine guard does, with a flag that
only the DX9 shaders set. A mesh knows the shaders it was made for and may not be drawn after it was freed. Remix's
options and lights are tables, and writes of options are counted. RTX Water answers whether it is calm and tells of a
change as it does around the switch. `source()` and `traced()` go through the events in the order of
[nativeloader_renderer.lua](../../companion/nativeloader/lua/autorun/client/nativeloader_renderer.lua).

```powershell
luajit tools\tests\poolrooms_renderer_harness.lua <folder of the scripts as plain Lua> packages\fixes\garrysmod\garrysmod\addons\gm_poolrooms_rtx visit [last]
```

The scripts need `glua_to_lua` first (GMod's `continue`); the test does that. `last` runs the hooks of an event in the
reverse order. "The map's look" below is: no draw, every material as its `.vmt` says, every prop shown. "The fixed look"
is the same but for the 6,008 curved triangles, drawn by the remaster while the map's own are not. "The remaster's look"
is: the 28 panels, the curved triangles and, with waves, the 11,093 of the caustics drawn once each, the map's curved
tiles not drawn, the openings' tag bound, all light shafts hidden and no other prop.

| Scenario | Checks |
|---|---|
| `traced` | Never switched: the remaster's look and settings, two draw hooks and no listener to an event of every frame besides, no material written while nothing is wrong, the maintenance repairs a lost flag, caustics follow the waves, a repeated event changes nothing |
| `per_body` | The shipped RTX Water face lookup and kind rules with adjacent and stacked pools. Checks discovery, map and player choices, a change in Source, repeated notifications, global waves and per-floor draw counts |
| `visit` | Off and on, twice, with waves: the fixed look from the event that announces Source, the map's look from the first picture of Source's shaders and for two minutes, no draw hook and no material written there, the lights kept; the remaster's look and settings in the event of the return; no mesh made or freed by a switch |
| `source_start` | Started in Source: the map's look, no mesh made, the settings and the lights given to Remix; all of it with the first return, the meshes made for the fixed shaders |
| `fixed_only` | A guard that cannot change the shaders: the fixed look for the whole visit, on a map that starts in Source too, whichever of the remaster's start and the announcement comes first; no mesh made for a switch |
| `no_flags` | Materials whose `$flags` read as nil after a reload, in both directions |
| `early` | Off and on before the remaster has started, Source announced while it waits, and reversals before any material was loaded anew |
| `arrivals` | Light shafts that come a tick before Source, during it and after it; one that is removed there |
| `waves` | RTX Water's waves turned on, and off, in Source; RTX Water that stops there and starts again after the return |
| `settings` | A visit writes no option, so a haze chosen after the map's first minute stays; the player's own values are back once the remaster has gone |
| `near_fog` | With "Remix fog near you" the sky's fog distance and direction stay, and only those; with another mist the next push sends the map's |
| `leaving`, `leaving_traced` | The map unloads in either renderer: no material written, no mesh, light or draw left, and no event brings them back |
| `menu_reload` | "Reload Poolrooms RTX" in Source; the DX9 shaders' own flag stays |
| `own_water` | Without RTX Water: the see-through flag and tag of the map's water go and come back |
| `guest`, `guest_late` | A guest of a host with the add-on: its own copy, with the hooks of its own that the loader's client module gives it, comes before the host's has started, and after it. Every mesh is drawn once, and the switch works |

**Arguments:** as above. **Output:** `PASS <scenario>`; an error and a non-zero exit otherwise. **Writes:** nothing.
