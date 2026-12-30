# Fire, smoke, steam and explosions

The game's side of simulated fire and smoke. The renderer (`d3d9.dll`, its `rtxfluid_*` functions) simulates the matter, lights it and lets fire light the
scene; this add-on tells it where matter comes from, what blows up and who walks through it. An original MIT add-on (Lua) with a small client module
([native/](native/README.md)).

**Every client works for itself.** Nothing goes over the network, and a server needs nothing: a server that has the add-on only hands the files on.

**The game's own effects are never taken away.** They run as they always did. The renderer leaves their sprites out of the traced picture near a source that it
simulates, and only then. So wherever something is not recognised, too far, too much, switched off, or Vanilla (Source) draws, the game's effect is what one sees.

## Files

| File under `addon/lua/` | What it does |
|---|---|
| `autorun/nlfluid.lua` | start: which file runs where, downloads for clients |
| `nlfluid/options.lua` | the settings, and what the renderer's options get of them |
| `nlfluid/core.lua` | when all of it runs: RTX start, module, renderer, the switch between RTX and Vanilla (Source), a map's start, clean-up and end |
| `nlfluid/watch.lua` | which entities burn or smoke; the timer and the hook that run while some do |
| `nlfluid/kinds.lua` | what each of those entities gives off |
| `nlfluid/sources.lua` | one place that matter comes from, as the renderer is told of it |
| `nlfluid/capsules.lua` | a body as one to six capsules |
| `nlfluid/blasts.lua` | explosions: the engine's own, and the effects of add-ons |
| `nlfluid/bodies.lua` | who moves near the matter |
| `nlfluid/sprites.lua` | **made** by [`tools/fluid_sprites.py`](../tools/fluid_sprites.py.md): the hashes of the game's own pictures of fire and smoke |
| `nlfluid/menu.lua`, `i18n.lua`, `i18n_data.lua` | the settings page in seven languages ([i18n/](i18n/README.md)) |
| `nlfluid/blood.lua` | liquid blood, if it is there: loaded with the others, and nothing to do with them |

Each has a page beside it. The global `RTXFluid` holds all of them.

## Entities

The game draws its fires and smoke in its client, and tells Lua nothing of them but that an entity is there. Its class says what it is, and the variables that
the server sends for it say how much of it: the module reads those by their names in the game's own tables (`RTXFluidNative.EntityVars`).

| Entity | Class for Lua, network's class | Becomes | By these variables |
|---|---|---|---|
| `env_fire` (`_firesmoke`) | `class C_FireSmoke`, `CFireSmoke` | fire | `m_flScale` or `m_flStartScale`: its size, the height of its flames in units; `m_nFlags`: bit 1 it burns |
| burning things and people (`entityflame`) | `class C_EntityFlame`, `CEntityFlame` | fire along the body: one to six capsules by hitboxes and bones, one to four through a thing's box | its parent, else `m_hEntAttached` |
| burning gibs | `class C_FireTrail`, `CFireTrail` | fire with black smoke, a line along the way | `m_nAttachment` |
| `env_smoketrail`, damaged machines | `class C_SmokeTrail`, `SmokeTrail` | smoke, a line along the way | `m_bEmit`, `m_StopEmitTime`, `m_SpawnRate`, sizes, colours, `m_Opacity` |
| rockets | `class C_RocketTrail`, `RocketTrail` | the same | the same |
| `env_dusttrail` | `class C_DustTrail`, `DustTrail` | dust, the same way | the same, `m_Color` |
| `env_smokestack` | `class C_SmokeStack`, `CSmokeStack` | smoke that rises | `m_bEmit`, `m_Speed`, `m_Rate`, `m_flBaseSpread`, sizes, `m_JetLength`; its render colour |
| `env_steam` | `class C_SteamJet`, `CSteamJet` | steam along its direction | `m_bEmit`, `m_nType` (1 is hot air: nothing), `m_Speed`, `m_Rate`, sizes, `m_JetLength` |
| smoke grenades | `class C_ParticleSmokeGrenade`, `ParticleSmokeGrenade` | much smoke for two seconds, then some until it fades | `m_flSpawnTime`, `m_FadeStartTime` |
| `func_smokevolume` | `class C_FuncSmokeVolume`, `CFuncSmokeVolume` | thin smoke along its box | `m_Density`, `m_Color1`, `m_Color2` |
| `info_particle_system` | `class C_ParticleSystem`, `CParticleSystem` | fire, smoke or steam by the name of what it shows; `explosion_huge` and `explosion_silo` blow up once | `m_bActive`; the name behind `m_iEffectIndex` |

A fire whose variables cannot be read is an ordinary one; everything that a map can turn on and off is left to the game then. Left to the game on purpose: embers,
floating dust, spores, plasma (`env_fire`'s second sort), and particle systems that Lua starts itself.

## Explosions

- **The engine's.** Grenades, barrels, rockets and `env_explosion` send the temporary entity `CTEExplosion`. The module notes it on its way and calls the add-on
  at once, from the same place where the engine calls Lua's own effects.
- **Add-ons'.** The effects `Explosion`, `HelicopterMegaBomb`, `WaterSurfaceExplosion` and `cball_explode` are wrapped; whatever was there before runs as it did.
- One explosion that comes by two ways within 0.05 s and 32 units counts once.
- **How large:** 0.52 of the radius within which it hurts (a hand grenade: 250 units, its fire 130), else by its magnitude, else 130; 24 to 640 units.
- **What it stands on:** a trace down, else to the sides and up. The dust gets the colour of the ground there, paler (`render.GetSurfaceColor`). Metal, glass, grates
  and water give no dust, and neither does the air.
- **Under water** there is only the wave. The same goes for `CTEConcussiveExplosion` (a blow without fire), `WaterSurfaceExplosion` and `cball_explode`.
- The game's flags count: no fireball, no smoke, no particles (no embers).
- `CTESmoke` and `CTEDust` are puffs of 0.15 s.

## What it costs

Nothing while nothing burns: no hook runs with each frame, and without an entity that could burn or smoke there is no timer. With such an entity somebody looks once a
second. While there is matter a hook follows the sources and those who move near them, twenty times a second. A source that stands still is told once a second.
At most 80 sources (the nearest) and 32 bodies.

## Settings

RTX Remix tab, Water and glass, **Fire, smoke and blood**. All are each player's own, kept by the game, at once in the running game. The large switch is on **New effects**, too.

| Setting | Default | Range | Renderer (`rtx.gmod.fluid.`) |
|---|---|---|---|
| `rtx_fluid_enable` | 1 | 0, 1 | `enable`; off, all matter is gone at once and the others keep their places |
| `rtx_fluid_explosions`, `rtx_fluid_fire`, `rtx_fluid_smoke` | 1 | 0, 1 | (nothing is told of that sort any more) |
| `rtx_fluid_quality` | -1 | -1 to 3 | `quality`: 0 low, 1 medium, 2 high, 3 ultra. -1: by the tier that the loader chose for the graphics card |
| `rtx_fluid_amount` | 100 | 25 to 200 % | `amount` |
| `rtx_fluid_smoke_time` | 100 | 25 to 300 % | `smokeTime` |
| `rtx_fluid_fire_brightness` | 100 | 25 to 200 % | `fireBrightness` |
| `rtx_fluid_fire_light` | 100 | 0 to 200 % | `fireLight` |
| `rtx_fluid_embers` | 100 | 0 to 200 % | `embers` |
| `rtx_fluid_blood` | 1 | 0, 1 | (liquid blood; the large switch has nothing to do with it) |

What nobody changed on the page is never written ([`renderer_options.lua`](../companion/nativeloader/lua/nativeloader/renderer_options.lua.md)). The console command
`rtx_fluid_status` says how it is doing: whether the module, the renderer, the engine's explosions and the entities' variables were recognised, and why not.

## Tests

`python -m unittest tools.tests.test_fluid_addon tools.tests.test_fluid_sprites` runs the add-on's own files under LuaJIT in a game that is hardly there
([the scenarios](../tools/tests/fluid_harness.lua.md)). The module has its own ([native/](native/README.md)). What needs the game is said there.
