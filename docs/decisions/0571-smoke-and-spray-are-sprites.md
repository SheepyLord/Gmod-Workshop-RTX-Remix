# 0571. Smoke and spray are sprites, wet is where water was, and the eye meets calm water

- **Status** Accepted 2026-12-24, in the round "alive".
- **Scope** `tools/remix_defaults.py` and the layer it makes; RTX Water's Lua (`cl_wet.lua`, `cl_reach.lua`,
  `cl_lens.lua`) and native core (`bead.h`, `breath.h`, `wavemesh.cpp`). Package only. Extends
  [0541](0541-what-a-body-does-in-the-water-is-found-part-by-part.md) and
  [0544](0544-see-through-particles-are-lit-from-a-grid-of-their-own.md).

## Context

- The classic install's lists had marked the engine's smoke, dust, spray, spit and rain as decals, because the
  renderer drew every see-through sprite black. Remix paints a decal on whatever lies behind it, however far: an
  explosion over a lake stood on the water as a hill of brown and black.
- A wet thing was wet all over but for one line, and nobody who walks could be wet.
- Coming up out of the water, large eggs with counted corners hung before the eye. And while the eye went under, one's
  own bow wave stood before it as a hill.

## Decision

1. **Ten pictures that the base game draws in the air only are particles**, named from the game's archives and not
   guessed. The generator of the shipped layer takes them out of every decal list as its last word. What is used on
   walls too stays a decal.
2. **Wet is told part by part**: a hitbox as a capsule with the stretch of it that was under water, or the side a
   splash hit. Bodies that lie share themselves out between their parts; who walks has places that end at their size,
   so the dry things they pass stay dry. A splash is a dome of flying water: one distance for each body near, one
   trace for each that is reached.
3. **Drops from near.** Nothing within 22 units of the eye; balls without corners by their size on the screen; a small
   fast one is a line of light. Strings of water follow a curve, gather into beads and break. When one comes up some
   twenty-five small drops fall past.
4. **The surface passes the eye once.** Near an eye the drawn heights are bent so that both sides meet at the height
   at rest just when the view changes from air to water. The simulation and the bodies know nothing of it.
5. **Breath under water** is single small bubbles that rise on their own way and end in a ring.
6. **Every water at its own height**: bubbles, spray and strings add the height of their own water.
7. **A full queue is not a broken one.** One refused picture is nothing; only after three seconds of refusing does the
   native core stop, it says why on the console and is taken back when the queue answers.

## Consequences

- A player's own `rtx.conf` or `user.conf` that names one of the ten pictures as a decal still wins. Pictures of
  add-ons are not known by name.
- At most 32 wet things, 12 bodies of them part by part, 256 places.
- As the surface rose to the eye a deep blue patch with a hard edge stood beside it for a third of a second, until
  [0580](0580-a-look-under-water-that-meets-nothing-sees-water.md).
- What thick smoke costs as sprites was not measured.
