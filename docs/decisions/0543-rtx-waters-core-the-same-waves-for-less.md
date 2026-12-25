# 0543. RTX Water's core: the same waves for less, a fine band, water in the air

- **Status** Accepted 2026-12-24, in the round "alive": the user's "I also want better Water [...] the water wave and
  interaction with ragdolls looks good but they and everything else can be improved, including the performance and
  effects". Amends decision 3 of [0319](0319-rtx-water-and-the-debug-module-on-both-engine-lines.md) (decision 9
  below). Decision 8 is replaced by [0570](0570-white-water-is-a-film-and-a-cloud.md) (what is sent for foam); the
  water at an eye and at its own height: [0571](0571-smoke-and-spray-are-sprites.md).
- **Scope** RTX Water's native core as module Version 6: a sixth patch on its source, `rtxwater-alive.patch`, in both
  module builds, on top of the earlier five (Ultra, [0374](0374-rtx-water-high-by-default-and-an-ultra-quality.md); a
  map's whole sea, [0396](0396-rtx-water-takes-a-maps-whole-sea.md); the camera in the water,
  [0440](0440-rtx-waters-camera-starts-in-the-water-under-the-surface.md)); its offline tests, the build pins and
  records. Package only.

## Context

- Two thirds of an update lay outside the waves: gathering neighbours, scalar loops, copies. Ultra left out tiles
  where water was busiest (134 of some 300 drawn). A floating crate kept its tiles alive for ever.
- Nothing shorter than 12 units of wavelength existed, splashes were matrices and sprites made in Lua, and the
  renderer took each new water mesh for something that had never been there.
- Handing the meshes over asked Windows about 16 MB of pages several times in every frame.

## Decision

1. **The waves stay.** Kernel, spring, damping, breaking and gravity (386) are the shipped ones. One pass over the
   tiles that move, a third buffer instead of a copy, AVX2 and FMA code chosen when the module loads; the plain loops
   stay and a test compares both. A tile about to be released runs out over its last 0.75 s instead of vanishing.
2. **Rest.** A body whose matrices have not changed (0.02 units, 0.03 degrees) is not rasterised again, a tile nothing
   stirs is kept but not stepped, and `Rest()` tells Lua that nothing is left to do.
3. **No tile is left out.** Every tile with waves gets 4 cells a side first, then detail by importance within the
   vertex budget, and never more than its waves need: between two nodes the slope may be off by a quarter of a degree
   near the eye, more farther off, so dying waves take fewer and fewer vertices (the budget had been spent to the last
   ripple). The edges of a finer tile lie on the coarser neighbour's, normals included. Towards water drawn flat,
   waves run out over 16 units. Calm water is one mesh for 128 x 128 tiles, split into blocks only while a wave runs
   in it.
4. **The fine band.** Up to 96 tiles near the eye that something small has stirred carry a second height field of
   2-unit cells with a filter of its own (69 taps). A body presses it with the difference between its outline at
   2 units and the first grid's picture of it; a small dent is shared between the grids with nothing lost or added,
   its fine part at most 0.55 of its radius deep. Dry cells stay flat (mirror images at corners fed waves). It fades
   4 s after the last thing that stirred it.
5. **Clear water in the air comes from the contact, not from events.** Each step the simulation tells how much deeper
   each limb reaches at each 2-unit sample. What goes in along an outline against open water, as fast as the limb
   itself moves, throws a crown of separate strands, 2 to 7 mm thick, each on its own ballistic path (no drop is
   larger than 4.5 mm in radius). A strand breaks from its tip down when surface tension would have pinched it off
   (0.80 r^1.5 s with r in units), into a bead for every nine radii. The hole behind a body closes after 1.35 sqrt(D /
   g) and throws a jet of short strings. Beads too small on the screen to be seen as lenses are drawn bright: clear
   ones were grey dots.
6. **White water** (`cards.h`, `runoff.h`, [0541](0541-what-a-body-does-in-the-water-is-found-part-by-part.md)) lives
   in the same module, on the same worker, in the same moving meshes.
7. **The renderer is told** by plain exports found by name: surface, waves, fine heights, white water as it is made,
   the flow that carries it (eddies shed by limbs), landing drops (`rtx_water_api.h`), and how wet things are that the
   game draws itself (`rtx_wet_api.h`). Each may be missing.
8. **White water goes by speed.** The churn of a limb is its change of depth times a share that grows from 60 to
   240 units a second of its own speed; a crest goes white when it rises faster than 40. Both are the same at every
   step rate and even along the way. Places fill up (a + b (1 - a)) instead of adding up: a body that falls in is some
   ten hits at one place.
9. **A render queue that is proven is not asked about again.** This amends 0319's "Each append validates the live list
   before taking any jobs". Its code is compared when another context or method answers than last time, and every 512
   hand-overs; its memory and whole list are walked eight times with calls in it, after that only both ends are
   checked, still under a guard. Another context, another method in its table or an unsound end starts over.
10. **What is no hit throws nothing** (an independent review of the core). Samples of a body over dry cells never
    reach the spray: a floor beside a raised pool lies lower than its surface. A step counts the time a body really
    took since it was last placed, not 1/60 s, so a long frame is no blow; one that has lain still may have set out up
    to 1/12 s before it was noticed. The size in a matrix is divided out before a limb's speed is worked out.
11. **Meshes go only when pictures have been made.** A new number given to `Flush` counts as a frame while at most one
    hand-over to the render thread is under way; without a render queue half a millisecond must have passed, except
    after `Shutdown`. A script that called `Update` and never `Flush` piled up a mesh for every update (1,328 in 1,440
    frames, up to 11 MB each, in the released module as well). After twelve such updates the picture stands still now,
    and goes on with the next counted frame.

## Consequences

- Module Version 6. `RTXWaterNative.Can` names what a build does, so an older add-on works as with Version 5 (nothing
  flies until it asks: `SetSpray`, `Drops`, `Burst`), and the new add-on works with an older module.
- The part's source stays GPL-2.0; the two renderer headers are MIT. Nothing of `wavesim.cpp` may go into the
  renderer.
- The modules grow from 314 to 629 KB.
- Most of what waves cost a frame is the way of their vertices to the card: at gm_construct's lake 6.9 to 7.2 ms while
  they run, 6.2 to 7.5 over calm water (1920x1080, Ultra, one launch; RESEARCH).
- Where the water moves the heights equal the shipped solver's to 0.00002 units; the last ripples of a tile fade out
  now ([RESEARCH.md](../RESEARCH.md)).

## Alternatives considered

- **Films of clear water**: the renderer splits a reflection off at the first clear surface only, so a film over a
  lake looks like a pane of dark glass however thin it is. Three versions of sheets were built and thrown away for
  this.
- **Waves that bend round boats and bodies and slow down in shallow water**: both change the waves the user likes, for
  something seldom seen.
- **A gravity of 515 instead of 386 for the waves**, tried once: no difference one sees.
