# 0713. Each water of a map by itself

- **Status** Accepted 2026-12-30: the user's "is it possible to setup detection of types of water. gm_construct having foam
  is fine, but other maps might have some pools which should be fully calm without wave or natural [foam]."
  Extends [0711](0711-the-renderer-makes-foam-where-water-breaks.md) and
  [0712](0712-foam-is-set-by-one-choice-or-in-detail.md).
- **Scope** RTX Water's add-on (`cl_kinds.lua`), runtime patch 0257 and one rule of the fixes module's option policy. Package only.
  RTX Water's native core is unchanged.

## Context

A map had one water: one type, one wave pattern, one answer to how lively its shores are. A swimming pool beside a lake got the
lake's waves, and with them its foam.

## Decision

1. **Faces that touch are one body**, and each body is judged by itself: pool (any basin that people built), lake, river or sea. A
   map says nothing of that, but it shows it. Up to 14 places on the water and 20 on its shore are asked by traces what lies
   under them and beside them, whether the sky is over them, and how deep it is. Size, length and the name of the water's own
   material count too.
2. **In doubt it is a pool.** A lake without foam is harmless, foam in a pool is wrong. Size alone makes no lake: something
   has to have grown there, or its name says so, or it has neither ground nor end.
3. **Pools lie still**: flat whatever waves the player chose, no foam from shores, wakes or rain. What falls in throws up
   white water that is gone in under two seconds. Rings and waves from bodies stay.
4. **No wind blows under a roof**, whatever the water is.
5. **The page says what was found** and lets the player correct the water they look at, for this map. **Pools stay calm** switches
   all of it. A map's profile may name kinds; the player's word counts more.
6. **The renderer learns it from one place a body** (`rtx.gmod.water.kinds`: a point and a box) and marks the tiles that water
   joins to it. A tile's kind rides in the unused bits of a word that every water shader reads already. The option is text, so the
   policy of what Lua may set has a form for it: eight numbers for each body and nothing else.
7. The work is done once, after the map's start, a millisecond of a frame at most.

## Consequences

- 65 maps with water that lay on this disk were judged offline: 296 bodies, 38 of them lake or sea. gm_construct's lake
  is a lake, every pool of the poolrooms maps a pool.
- A pond between concrete walls, or a flooded street, is calm.
- The water's colour is still one for the whole map: the native core makes one material.

## Alternatives considered

- **The renderer looks itself**: it knows no names of materials and no surface properties. **A material for each body**: needs a
  new native core, for a colour that nobody asked for yet. **A list of maps**: there are thousands.
