# caustics.lua

"Light through glass" on the Glass settings page: the light that glass, lenses and mirrors bend and gather. As [`shine.lua`](shine.lua.md) it hands its settings to the renderer
through the companion's `renderer_options.lua`, which writes only what somebody changed here.

| Setting | Default | Renderer option |
|---|---|---|
| `rtx_glass_caustics` | 2 | `rtx.gmod.caustics.quality`: 0 off, 1 low, 2 medium, 3 high |
| `rtx_glass_caustics_strength` | 100 | `rtx.gmod.caustics.strength` (1) |
| `rtx_glass_caustics_colours` | 150 | `rtx.gmod.caustics.dispersion` (1) |
| `rtx_glass_caustics_lamps` | 1 | `rtx.gmod.caustics.lamps` |

The net of sunlight under water is RTX Water's setting `rtx_water_caustics`; its slider stands here a second time and is the same one.
