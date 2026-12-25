# 0541. What a body does in the water is found part by part, and white water is made of cards that fly

- **Status** Accepted 2026-12-24, in the round "alive". Extended by [0571](0571-smoke-and-spray-are-sprites.md) (who
  gets wet, drops from near, breath under water).
- **Scope** RTX Water's Lua (`cl_contacts.lua` and the files its
  [page](../../packages/fixes/garrysmod/garrysmod/addons/rtx_water/lua/rtx_water/cl_contacts.lua.md) names), `cards.*`
  and `runoff.*` in its native core, `tools/water_textures.py`, one question in the companion's blood effect. Package
  only.

## Context

- One entry and one exit for each entity drove all splashes: a person lying on the water who lifted a hand made none,
  a slow lift none, a body falling flat one splash from the middle of its box.
- Clear geometry never looks white in a path tracer, so a splash was a handful of glass beads.
- Nothing was heard but the engine's three clips, always as loud, and nothing at all from a ragdoll.

## Decision

1. **Each part of a body meets the water by itself.** The matrices that the native core gets anyway are read once more
   in Lua, some 6 microseconds a body and sample, without garbage. Each part has its share under water. Going through
   an eighth of its height (2.5 units of a tall part) at more than 45 units a second down, 20 for hands and feet, is a
   slap; the way up is a pull. Parts of one sample are one hit with a common outline.
2. **Nothing thrown in or torn out goes unnoticed.** What is near the water but not at it is asked for its place once
   a scan and looked at when it has moved; what went through the surface before its parts were read makes its hit from
   the side it was on. The water's own rise under a body counts for 25 units a second at most, because the quick small
   waves a body makes itself run under it. Beside a raised pool or a fountain a part counts only where there is water
   at its own place.
3. **White water is cards.** Torn water is white because it throws back all light. It is made of small cut-out cards
   with drawn pictures of tearing water, solid, so that they get full light, shadow and reflections under every sky.
   Lua says where clouds of it are thrown, how hard and how much; each card flies by itself in the native core, under
   gravity and against the air, and all are one mesh a picture whose vertices know where they were in the one before.
   The cards let light through, most of it straight on, as drops do (depth 0.7 at a measurement distance of 1,
   anisotropy 0.75; the same numbers in the core and in `materials.usda`), so the sun behind a splash makes it glow.
4. **What runs off a body hangs on it.** Lua names the place on the body sample by sample, the core lets the water
   fall from there.
5. **One body is one splash.** It may throw 24 clouds at once and 12 more in each second after that, so that ten limbs
   do not add up to an explosion; and a body that goes in part by part throws the crown of all that has gone in within
   the last 0.15 s, not ten small ones.
6. **Sounds** ask `NLSounds` for `water.<kind>` with a physical strength
   ([0538](0538-the-packages-sounds-are-a-part-of-their-own.md)) and fall back to the game's clips; the first body
   near water has the likeliest made ready, because a clip's first play stops the game for 1 to 11 ms. The engine's
   own splash is left out where a body of ours is at the water, held for 0.12 s elsewhere, and played when nothing of
   ours sounded there.
7. **It rests.** Three seconds after the last body, drop and wave: no Update, no Flush, no body is read.

## Consequences

- Others can ask (`RTXWater.Wet`, `Level`, `DepthAt`), listen (`RTXWater_Contact`) and let small things fall in
  (`RTXWater.Touch`, which the glass uses).
- Lua tells the renderer how much light the water itself throws back, by its type (`rtx.gmod.water.scattering`), and
  the player's factor for it (`rtx.gmod.water.lightInWater`), which it leaves alone while the page's slider stands at
  100: RTX Remix has the same slider in its own menu.
- At most 12,288 cards, 96 strings, 48 puffs of mist, 160 wet marks, 32 wet things, 20 touches a second.
- Crates, barrels and the game's own people get wet, too, part by part since
  [0571](0571-smoke-and-spray-are-sprites.md); a thing as large as a boat does not. What floats dries from above, half
  a unit a second, down to where the water stands.
- Without a native core that can (`Can.BodySpray` 2, `Clouds`, `Runoff`, `Drops`, `Burst`) there is white water only,
  drawn from Lua as fixed meshes, at most 56 clouds; the page greys what is missing and says why.
- Mist exists only with a renderer that lights sprites
  ([0544](0544-see-through-particles-are-lit-from-a-grid-of-their-own.md)), which the core knows
  (`Stats().rendererKnowsWet`); the player's option is never set.
- The companion's blood effect asks once (`NativeLoaderBloodImpact`) whether somebody knows the water at a wound:
  under water it is a cloud.

## Alternatives considered

- **Whole clouds as fixed meshes that take turns**, the first version: the renderer mistook them for one another and
  smeared them grey. They remain as the way without a core that can.
- **Clear sheets of water from Lua**, vertex by vertex: they looked like blades of glass, and with the released core
  one moving ragdoll cost 0.80 ms a frame (offline, by counted calls).
- **The renderer's own GPU particles** for spray: no light under the default sky when they were tried.
- **A film of water over the player's whole view** when they come up: it cut away what they hold in their hands
  (RESEARCH). Drops run down the view instead.
