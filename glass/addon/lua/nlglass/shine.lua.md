# shine.lua

Client. How glass shines: four settings of the renderer that a player finds on the **Glass settings** page and not only in Remix's
developer menu. `NLGlass.Shine.Rows(panel)` draws them; [`menu.lua`](menu.lua.md) calls it.

| Setting | Default | Range | Renderer |
|---|---|---|---|
| `rtx_glass_edges` | 100 | 0 to 125 % | `rtx.gmod.glassEdgeGlints`, 2.0 at 100; beyond 125 the edges in the sun are as thick and white as chalk |
| `rtx_glass_light` | 1 | 0, 1 | `rtx.gmod.glassLight`; off, broken glass throws no shadow |
| `rtx_glass_light_bands` | 100 | 0 to 200 % | `rtx.gmod.glassLightPattern`, 1.0 at 100; grey while the light is off |
| `rtx_glass_lamps` | 100 | 0 to 200 % | `rtx.gmod.lampGlints`, 1.0 at 100: the mirror of glass and water, and glints on shards |

Each player's own, kept by the game, at once in the running game, nothing left running. Written through the companion's
[`renderer_options.lua`](../../../../companion/nativeloader/lua/nativeloader/renderer_options.lua.md): never while nobody changed
them here. They join `NLGlass.Config.Debris`, which the page's reset walks. `rtx.gmod.solidGlass` is no setting for players:
without it the rims of broken glass are black.

Tested by [`test_effect_settings.py`](../../../../tools/tests/test_effect_settings.py.md) and
[`test_glass_shine.py`](../../../../tools/tests/test_glass_shine.py.md).
