# fluid_probe.lua

Puts fires, smoke, steam and explosions into a single-player test session, and checks there what the module of [`fluid/`](../../fluid/README.md) reads of the game. Run the file in both realms
(`gmod_lua` of the [game driver](../gmod_mcp/README.md) with realm `server`, then `client`, or `lua_openscript` and `lua_openscript_cl`), in a test copy with `sv_cheats 1`, never in the user's own game.

| Console | What |
|---|---|
| `rtx_fluid_scene` | before the player: four `env_fire` of 24 to 160 units, a burning crate, pallet and drum, a burning citizen, a chimney, a steam jet, a smoke trail, a smoke grenade's cloud, the particle system `fire_large_01` |
| `rtx_fluid_scene fire`, `burning`, `npc`, `chimney`, `steam`, `trail`, `volume`, `system` | one of them |
| `rtx_fluid_scene bang`, `barrel`, `rocket`, `effect`, `water` | blows something up 300 units ahead: `env_explosion`, a drum, a missile, the effect that add-ons use, the water's |
| `rtx_fluid_scene clear` | takes the scene away |
| `rtx_fluid_check` | client: whether module, renderer, explosions and entities were recognised; the variables that the module reads of every entity (place, skin, scale, collision group, colour) held against Lua's own answers; what each watched entity gives off and what became of it |

`rtx_fluid_check` ends with `RTX_FLUID_PASS`, or `RTX_FLUID_FAIL` and before it a line `RTX_FLUID_WRONG` for each number that differs. On each engine line (public, dev, x86-64) it has to pass once: the module was written from the game's files, without a
game ([RESEARCH.md](../../docs/RESEARCH.md#what-the-client-knows-of-fire-smoke-and-explosions-30-december-2026-utc)).

What to look at besides: that an explosion shows no sprite of the game's in its first picture, that a burning citizen's flames follow the limbs, that a rocket's trail has no gaps, that fires go on while the game is paused, and that
Vanilla (Source) and `rtx_fluid_enable 0` bring the game's effects back at once.

Changes the current scene only; writes no file and no setting; no exit code.
