# 0712. Foam is set by one choice, or in detail

- **Status** Accepted 2026-12-30, with [0710](0710-foam-covers-a-share-of-the-water-and-opens-by-holes.md).
- **Scope** RTX Water's page and settings (`cl_menu.lua`, `cl_options.lua`, `cl_core.lua`). Package only.

## Decision

1. **How the water foams**: None, Subtle, Natural (default) and Stormy sea, one choice that sets the numbers below it. A mix of
   one's own shows as such.
2. **Foam in detail**: how long it lasts, foam at shores, on breaking waves and behind what moves, the size of its holes, its
   density and its quality, in percent of what the renderer is made with. As for every effect, what nobody changed on
   the page is not written, so the Remix menu's values stay.
3. **Stormy sea raises waves of the wind** (the renderer's own, off since 0557), because a storm on a mirror is no storm. Leaving
   that choice, or a slider of its own, calms the water again. Every other choice leaves the water calm.
4. **How long foam lasts goes by the water**: 5 s in a pool or a spring, 6 in a lake, 9 in the sea and in murky water, 11 in
   mud. How lively shores are goes by the waves that are chosen: none for calm water. A map's profile may say otherwise
   (`lapping`, 0 to 1).

## Consequences

- An older renderer refuses the new numbers once; the rows are grey then.
- Quality 1 of 3 leaves only the game's own splashes, for small cards.
