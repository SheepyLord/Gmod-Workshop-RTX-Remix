# 0743. What the game lets through holds no broken glass

- **Status** Proposed 2026-12-30, for the user's [issue 90](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/90): "Broken Glass rest on
  invisible mesh that does not actually collide".
- **Scope** The glass add-on (`debris_scene.lua`) and its module (`bsp.cpp`), package only.
- **Goes with** [0084](0084-glass-one-way-interaction.md) (the game's things as mirrors in the glass's own physics) and
  [0579](0579-loose-glass-lies-on-what-stands-there.md) (what loose glass may lie on).

## Context

Broken glass has physics of its own, which knows the map and the things in it. A thing the server moves has no physics object on the player's
computer, so its box stood in until its shape was known, and for good where there is none. Maps set out grass as a `prop_dynamic` that says it is
solid by its model's shape, while that model has none. The game lets everything through. Shards lay on the box, 25 units over the ground.

The same goes for a map's terrain patches: a mapper can switch off their collision. The module took them all for ground.

## Decision

1. **A thing is air** when it has no physics object here and the game says it is not solid, or when it is called solid by its model's shape and
   the model has none (no `.phy` file beside it; asked once a model). It is not told to the module, and what lay on it falls.
2. **Not judged this way:** scripts' own entities, which may bring a shape their model does not know of; things that are solid by their box; and
   models whose files the game does not show.
3. **A terrain patch is no ground** when the mapper has switched off collision with both things and people: a tarp, a poster, a row of trees.
   With only one of them off it stays ground. Things fall through such a patch, but one sees a floor there and walks on it, and glass that sinks
   into a floor looks worse than glass that lies on it.

## Consequences

- On the reported spot 207 of 256 pieces lay in the air before, and none of 181 after ([facts](../RESEARCH.md#map-grass-that-only-looks-solid-30-december-2026)).
- The second rule needs the new module, the first works with the old one too.
