# 0768. Pool floor caustics follow the water above

- **Status** Proposed 31 December 2026.
- **Scope** The Poolrooms remaster and RTX Water's client Lua. Extends
  [the rules for individual bodies of water](0713-each-water-of-a-map-by-itself.md).

## What happened

The renderer kept all 17 pools of `gm_poolrooms` flat with **Pools stay calm** on.
Choosing swell for the map still lit parts of the floor with moving streaks.
The remaster drew its entire caustic mesh whenever the map's wave pattern was active.
In matched 1920 × 1080 views, the first increase of more than 30 levels in mean RGB
across that boundary fell at pixel 1244 on row 600 and pixel 1280 on row 812.
Projecting the edge of the mesh through the flat water predicted both positions.

## Decision

Share the renderer's pool rule with the remaster. A player's choice for a body comes first,
then the map profile, then detection. A roof keeps wind out. The pool rule decides
whether the chosen waves can reach that body.

The remaster waits for discovery. With global calm or all pools protected, it draws no
caustics. Where only some are protected, each floor cell takes its rule from the lowest
water face over its centre. This distinguishes stacked pools and openings in a face.
Leave out a cell that has no such face. With no protected pools, keep all 11,093 triangles
of the authored mesh. Older versions of RTX Water that expose only global waves keep
the original behaviour.

The first classification and changes in protection send `RTXWater_PoolRulesChanged`.
Global wave changes keep their own event. Repeated choices that leave the same floors
active reuse the existing mesh. A change made in Source is picked up on return to
path tracing. The remaster does no per-frame discovery and writes no settings for this.
