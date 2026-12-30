# blasts.lua

Client. `RTXFluid.Blasts`: [explosions](../../../README.md#explosions).

- `Start()`, `Stop()`: asks the module to notice the engine's explosions (`RTXFluidNative.OnEvent`), or to let go. `Arrived()` is what the module calls: from within the engine's handling of a temporary entity, as Lua's
  own effects are called, so the renderer knows of the blast before the first picture with its sprites.
- `Wrap()`: once a map, at the first start of all this (half a second after `InitPostEntity` at the earliest), puts itself before the effects `Explosion`, `HelicopterMegaBomb`, `WaterSurfaceExplosion` and `cball_explode`. An effect that an add-on had registered runs from within
  ours; without one the engine's own does (`util.Effect(name, data, false)`). Loaded again in a running game, it stands there once.
- `Add(e)`: one explosion, `{position, radius, magnitude, scale, flags, reach, wave}`. Counts one that comes twice within 0.05 s and 32 units once, finds the ground and its colour with one to six traces, and tells the renderer.
- `places`: the last 32 for 14 seconds: [`bodies.lua`](bodies.lua.md) looks for people near them.

Farther than 12,000 units from the eye an explosion is the game's alone. An error in all of this is reported once and does not reach the effect that was there before.

Its engine calls (`util.TraceLine`, `util.PointContents`, `render.GetSurfaceColor`) are those that Lua's effects make at the same moment.
