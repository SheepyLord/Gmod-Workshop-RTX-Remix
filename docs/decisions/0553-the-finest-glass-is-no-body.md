# 0553. The finest glass is no body

- **Status** Accepted 2026-12-24, in the round "alive". Amended by
  [0567](0567-what-is-left-in-a-frame-is-loose-glass.md) (what stands in a frame) and
  [0568](0568-loose-glass-gives-way.md) (grains instead of crumbs and drifts where the module and the renderer can).
- **Scope** The glass add-on's `debris_crumbs.lua` (new), `debris_detail.lua`, `debris.lua` and `fracture.lua`.
  Package only. Amends [0076](0076-glass-bounded-break-density.md) and [0087](0087-glass-shards-and-environment.md)
  (300 pieces of tempered glass, the smallest pieces as bodies) and the piles of
  [0079](0079-glass-pile-consolidation.md).

## Context

Half of a break's pieces were smaller than a fingernail, each a rigid body and a draw.

## Decision

1. **Pieces below two square units, the spray, the powder and the dice of tempered glass are crumbs.** They fall and
   bounce on a floor that a few traces found, one mesh a frame (1,100 at most), a few meshes for good when they lie,
   each with grains around it.
2. **Clumps of tempered glass** (120 at most) are bodies until their fall ends, then dice.
3. **What lies in masses is a drift**: seven shapes made once and shared by every break. Three heaps of dice are low
   hills whose picture shows thousands of pieces cut out one by one, with some two hundred real ones on them and a
   flat ring of the same dice round them; they rise out of the floor as the glass pours, along the wall the pane stood
   in. Dice also run out over the floor the way a clump flew that came down away from the wall. Two are beds of
   splinters. No outline is round. All broken windows share 120 drifts, at least four for each, and single dice and
   rings are drawn within 450 units: after a blast in a house the drifts had cost 500 to 650 draws a frame for two
   minutes (offline).
4. **Shards of a whole break may hold in their frame for a while**, drawn in shared meshes without a body, and only
   where somebody looks.

## Consequences

- Crumbs do not meet props or characters.
- A drift needs a flat floor (four traces); on stairs and kerbs only crumbs lie.
- What a break makes in one frame decides whether the game stalls: that code is kept from LuaJIT's compiler, and
  nothing in it may make a table or a vector for each crumb.

## Alternatives considered

- **Pieces through the Remix API** from the native module: 200 pieces with a matrix cost 0.08 ms of engine calls, so
  it could have saved a millisecond or two in the heaviest second of a break, for an unknown price in the renderer.
