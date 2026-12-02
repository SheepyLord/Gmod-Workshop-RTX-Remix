# active_world.lua

The world a body of the Dynamic Active Ragdoll is in
([ADR 0307](../../../../../docs/decisions/0307-active-ragdolls-walls-weapons-hands-and-varied-reactions.md)):
experimental, off by default. The server's alone: [active.lua](active.lua.md) includes it past its client part and
calls it, and nothing here runs by itself (no hook, no timer). It is never sent to a client.

The engine moves each body in a world of its own, which this file reads from the game:

- **What stands still** (`W.Still`, the filter of every trace here): the map, the brush entities that do not move by
  physics, props a player froze, and what stands without the physics moving it (a pane of the glass add-on, a door,
  a scripted wall). Never a character, a ragdoll, a weapon or a body shape: what moves meets the body's shapes
  ([active_body.lua](active_body.lua.md)) instead. The traces take everything solid (`MASK_SOLID`) and the filter
  leaves out what moves: with the game's brush-only mask, as in the second round, the game's own rule drops every
  entity that is no brush before the filter is asked, and a frozen prop or a pane of glass was neither a wall nor
  ground (the third round's first PoC run: no tile on a frozen plate 40 units behind a body).
- **The ground** (`W.Sample`, `W.GroundUnder`, `W.Raise`): a 25 by 25 grid of heights traced down round the hips,
  kept as sampled in `st.heights` and given to the module's `World` raised by the body's lift (`st.raised`; a living
  character's, [active_model.lua](active_model.lua.md)'s `M.Lift`). A sample that begins inside something has no
  height of its own: with walls on it takes its neighbours' (`M.FillGround`, three cells deep), with the setting
  `mmdhl_active_ragdoll_walls` at 0 it is the wall itself, as it was in the second round. `W.GroundUnder` also
  returns the thing that is the ground there.
- **Walls** (`W.Tiles`): 48 sweeps of a small box (`util.TraceHull`, 6 units wide, as high as its band) out from the
  upright through the hips, in 16 directions at three heights that leave no gap from over a step (19 units) to over
  the head; each surface met becomes a box of the module's `Boxes` (`M.WallTiles`). A box, not a line: a post or a
  railing's bar between two lines would be no wall at all. Taken before a body's first step, then every 0.1 s
  while it moves and every 0.5 s while it stands (`W.EVERY`, `W.EVERY_STILL`), and at once after something broke;
  when most sweeps begin inside something the tiles it has stay. With walls off the engine is told of none.
  Measured in the PoC beside a frozen plate: 0.23 ms for the 48 sweeps with their tiles (a sweep 3.7 µs with the
  filter, 2.2 with the brush-only mask and none), 2.2 ms for the ground's 625 lines (2.0 µs each). A list of the
  body's own things for each trace to pass, tried in the filter's place, was no faster (3.9 µs a sweep).
- **What breaks** (`W.Breaks`, `W.Glass`): a tile on a pane of the glass add-on (`NLGlassDefinition`), a
  `func_breakable` or a `func_breakable_surf` is remembered with its thing (`st.tileEnt`, `st.glass`), and so is such
  a thing under the body (`st.under`, from `active.lua`'s ground trace: a glass roof). Before each step every part
  of the body (its hull's middle and reach, the engine's `Pose` and `Motion`) is tried against them
  (`M.TileMeets`); the part that brings the most hits the thing once, as crushing damage of
  `M.GlassDamage(M.GlassMass(...))` scaled by `mmdhl_active_ragdoll_glass` (0: never), at the part's place and with
  its momentum, and not again for 0.4 s. What the thing makes of it is its own affair; the walls and, for a floor,
  the ground are taken again at once, so a thing that broke is no wall in the very step that would have stopped the
  body at it. The body's shapes pass the glass add-on's panes for the same reason.
- **Deep water** (`W.DeepWater`, `W.Water`): the engine floats a body whose hips are near the surface and, told of
  shallow water, floated one that stood in it; so only water at least 0.8 of the standing hips' height deep is told
  to it (the module's `Water`), looked at twice a second. `active.lua` asks `W.DeepWater` before a lying character
  gets up: nobody stands up in deep water.

Tested outside the game by [`tools/tests/hotloader_active_harness.lua`](../../../../../tools/tests/hotloader_active_harness.lua.md)
(scenarios `walls`, `glass`, `lift`, `variety`).
