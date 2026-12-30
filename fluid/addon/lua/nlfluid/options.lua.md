# options.lua

Client. The eleven settings (`rtx_fluid_*`, [the table](../../../README.md#settings)) and what the renderer gets of them, by the rules of
[ADR 0572](../../../../docs/decisions/0572-every-effect-has-a-switch-a-player-finds.md): a switch for each sort of thing, one number for each effect, 100 percent as the renderer is made, off at
once, and a large switch that leaves the others as they are.

- `RTXFluid.cv`: the settings by short names (`enable`, `explosions`, `fire`, `smoke`, `blood`, `quality`, `amount`, `time`, `brightness`, `light`, `embers`).
- `RTXFluid.SETTINGS`: `{{name, default}, ...}` for the ways back to the defaults.
- `RTXFluid.Wants(id)`: whether `"explosions"`, `"fire"` or `"smoke"` is to be simulated.
- `RTXFluid.Quality()`: 0 to 3. With the setting at -1 it is the tier that the loader chose for the graphics card (`activation.performance_tier` in
  `data/native-loader/status.json`: low 0, medium 1, high 2), high when the report does not say. The renderer has the same numbers from the tier's own settings as long as nobody touched the page.

`rtx.gmod.fluid.enable`, `quality`, `amount`, `smokeTime`, `fireBrightness`, `fireLight` and `embers` are written through the companion's
[`renderer_options.lua`](../../../../companion/nativeloader/lua/nativeloader/renderer_options.lua.md): never while nobody changed them. Without the companion they are not written.

`rtx_fluid_blood` is made here and read by `blood.lua`. A change of the large switch or of a sort calls `RTXFluid.Changed()` ([`core.lua`](core.lua.md)).

Tested by [`test_fluid_addon.py`](../../../../tools/tests/test_fluid_addon.py.md) and [`test_effect_settings.py`](../../../../tools/tests/test_effect_settings.py.md), which also holds the defaults
against the renderer's.
