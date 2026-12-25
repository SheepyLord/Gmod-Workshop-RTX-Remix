# cl_contacts.lua

What each part of a body does at the water's surface (the RTX package's ADR 0541). `cl_ripples.lua` finds who is at the water, `cl_bodies.lua`
reads where its parts are 60 times a second (a character's hitboxes, a thing's hull); this file compares two such samples of each part
and says: it goes in, it comes out, it is dragged along, it drips, the head went under. Several parts in one sample are one hit with a
common middle, length and width.

| File | What it makes of that |
|---|---|
| `cl_ripples.lua` | waves: a cavity that closes where something went in, a suction where something came out |
| `cl_splash.lua` | clear water in the air, all of which flies in the native core: it throws the water of bodies by itself, Lua adds drips, bullets, blasts and the player's settings. Only with a core that can do all of it (`RTXWaterNative.Can`: `BodySpray` 2, `Clouds`, `Runoff`, `Drops`, `Burst`) |
| `cl_white.lua` | white water: where it is thrown, how hard and how much (`Clouds`), and air under the surface |
| `cl_clouds.lua` | the same white water drawn from Lua, coarser, where no core lets it fly |
| `cl_runoff.lua` | water that runs off in the first seconds: thin strings that hang on the lowest points of the body (`Runoff`) |
| `cl_wet.lua` | crates and barrels look wet up to the water's line, and where a splash hit them; the game's own characters and their bodies part by part (`Wet`). Not what is as large as a boat |
| `cl_reach.lua` | who stands beside a splash gets wet, and characters in the rain |
| `cl_mist.lua` | the finest spray, soft sprites, only with a renderer that lights them |
| `cl_prints.lua` | wet soles, spots and puddles on the ground |
| `cl_under.lua` | breath under water, air from a mouth for who drowns, blood in it |
| `cl_lens.lua` | drops that fall through your own view when you come up |
| `cl_sounds.lua` | what one hears, on the RTX package's clips (`water.<kind>`) or the game's |
| `cl_ride.lua`, `sv_ride.lua`, `sh_stand.lua` | floating things ride the waves; a character stands on the water |

## For other add-ons (client)

- `hook.Add("RTXWater_Contact", id, function(ent, what, pos, speed, area, part) end)`: `what` is `"slap"` or `"pull"` (parts meet or leave
  the water; `speed` how fast, `area` units^2 of them, `part` which hitbox, 0 for several), `"in"` or `"out"` (the first part goes in, the
  last comes out), `"under"` or `"up"` (the head; for `"up"` `speed` is the seconds it was under). At most 32 a frame, and nothing is made for it
  while nobody listens.
- `RTXWater.Wet(ent)`: how wet it is, or nil: `amount` 0 to 1 (dry about a minute and a half after it came out), `share` under water now, `line`
  the water's height while a part is in it, `head`, `since`, `parts` and `bones` (one entry a hitbox). The table is filled again at each call.
- `RTXWater.Level(x, y, z, within)`: the water's height there, with the waves when the native core can say; nil without water.
- `RTXWater.DepthAt(pos)`: how deep a point is under water, nil when it is not.
- `hook.Add("RTXWater_Touch", id, function(ent, kind, x, y, z, reach, top, amount) end)`: water lands on a body: `kind` `"splash"`, `"spray"`,
  `"drip"` or `"rain"`, from where, how wide and high it flies, and how much of it lands there (`cl_reach.lua` says each number).
- `RTXWater.RainAt(pos, filter)`: how hard it rains on somebody whose highest point is at pos, 0 to 1; nil when it does not.
- `RTXWater.Bubbles(at, kind, strength)`: air from a mouth under water: `at` a place, or a function that returns the mouth's place now and which way
  it faces (nil ends it); `kind` `"few"` (a breath is held), `"string"`, `"burst"` (the air runs out) or `"last"`. Returns whether there is any.
- `RTXWater.Spit(at, dir, strength, ent)`: somebody (`ent`) coughs up water: thin strings for up to half a second that break into beads, drops, a
  wet spot. `at` as for `Bubbles`, `dir` the way it faces if `at` does not say; `strength` 0.3 a cough, 1 the first of it.
- `RTXWater.OwnBreath(ent, true)`: you say when this body lets go of air under water; `false`: RTX Water does again.
- `RTXWater.SameBody(old, new)`: `new` goes on where `old` was (somebody becomes a ragdoll): as wet, and dripping. While both are there.
- `RTXWater.Share(id)`: how much of an effect the player wants, 1 as made, 0 none of it: `splashes`, `foam`, `mist`, `drips`, `bubbles`, `prints`,
  `wet`, `lens`, `sounds`; `RTXWater.WetSeconds()`: until something wet is dry.
- `RTXWater.Touch(pos, radius, speed)`: a small thing without an entity (a shard of glass) meets the water: a ring, a speck, a faint plop, at most 20 a second in all; returns whether there is water.

On the server: `RTXWater.SurfaceAt(pos, ent)`: the height of the water over a point in it, or up to 80 units under one; nil without any. With
`ent` the wave counts that this game rides that body on (`sv_ride.lua`).

A sample of a body takes 4 to 6 microseconds and makes no garbage. The tests:
`tools/tests/test_rtx_water_contacts.py` in the package's repository.
