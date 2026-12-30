# 0703. Blood is a liquid, simulated beside the game's thread

- **Status** Proposed 2026-12-30.
- **Scope** `fluid/native/blood*`, `fluid/addon/lua/nlfluid/blood.lua`, `packages/blood`. The simulation is described in
  [`BLOOD.md`](../../fluid/native/BLOOD.md).

## Context

The package's blood was drops that fall. Blood that is shot out of a body leaves as sheets and threads that stretch, neck and tear; it splashes, runs and drips.
A grid like that of smoke cannot hold threads of a millimetre, and a few hundred drops do not need a graphics card.

## Decision

1. **Particles with threads between them, on a processor thread of their own**, in fixed steps of 1/120 s and drawn ahead by what is left over of a
   picture's time. Nothing is allocated while it runs. The game's thread hands over what happened and takes back questions.
2. **Lua answers what the map is like.** Traces belong to the game's thread; neighbours in a thread share one, and an answer counts from the next picture.
3. **It is a surface, not sprites:** one moving mesh with a motion for each corner and one still mesh for what lies, a material for each colour, through the
   package's own Remix calls.
4. **The drops of before stay as the way back.** `rtx_fluid_blood 0` brings them back, and Vanilla (Source) shows the game's own. The amount is that of
   today, and marks still come from what the package has.

## Consequences

- At most 1,500 drops, 160 wet spots and 20,000 triangles; measured 0.33 ms a picture on its own thread with that many in the air. In the game, somebody shot
  ten times a second: no difference in the mean frame time at 1080p, 0.3 ms at 4K ([ADR 0700](0700-fire-and-smoke-are-simulated-in-the-renderer.md#measured)).
- Crumbs of a steep splash beside a thin wall can end up behind it.
- Streams are in the module; nothing uses them yet.
