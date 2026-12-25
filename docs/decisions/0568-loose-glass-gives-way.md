# 0568. Loose glass gives way, and tempered glass comes down as a curtain of dice

- **Status** Accepted 2026-12-24, in the round "alive": the user's "tempered glass effect (and other) need
  improvement, the glass fragments should be interactive".
- **Scope** The glass add-on and its native module, with three exports of the renderer (runtime patch 0184) that are
  looked up by name. Package only. Amends [0553](0553-the-finest-glass-is-no-body.md): where the module and the
  renderer can, its crumbs and drifts are replaced.

## Context

The finest glass had no body: crumbs fell on a floor that a few traces had found, dice lay as pictures on low hills.
It cost little and nothing moved it. Tempered glass came down as some fifty rigid boards that each turned into a hill.

## Decision

1. **Grains.** Dice, splinters and powder are points with a size and a turn in the glass module, stepped on the
   physics' own thread: gravity, bounces, friction, heaps that stand on a height field of one unit. Soles, props,
   ragdolls, doors and held things push them aside; bullets and blasts throw them. What came to rest is asleep and
   costs nothing but a step every three seconds.
2. **Drawing.** The module hands its meshes to the path tracer itself: one mesh a frame for what moves, which says
   where each corner was before, and a still mesh for each square of 16 units of floor. Half of the dice are clear
   glass, the others show what one sees in a die.
3. **Tempered glass** comes down as up to 300 plates of a net: the web of cracks runs out from the blow, plates let go
   from there outwards, hang by the edges they share and in the frame, crumble at their corners, fold, and are dice
   where they meet something. Neither Lua nor the server knows a piece of it.
4. **A pile of window glass** is one thin sheet a shard. Closed bodies of glass that touch hold on to a ray, and piles
   were black.
5. **What a bullet leaves on a pane is ours alone** (`ENT:ImpactTrace`).
6. **Settings**: how readily broken glass on the floor gives way (0 to 200 %), glass left in the frame, sounds of
   glass.

## Consequences

- With an older renderer, or without RTX, the crumbs and drifts of 0553 stand in. At most 3,072 grains move at once.
  They are each player's own, like the shards.
- It came to rest on the map's floors only, until [0579](0579-loose-glass-lies-on-what-stands-there.md).
- What it costs the card is not measured.

## Alternatives considered

- **A rigid body for each die**: 0.1 ms and more for a hundred. **The renderer's own point instances**: no motion of
  its own for each. **Meshes through the game's library**: a quarter of a microsecond a corner on the main thread.
  **Pictures on hills that deform**: one sees that they are pictures.
