# active_world.lua

`W.ImpactSurface` checks the nearby floor or a short trace in the direction of travel when a fast body abruptly loses motion. Projecting velocity onto the hit normal gives the impact speed for the reaction.

The world a body of the Dynamic Active Ragdoll is in
([ADR 0307](../../../../../docs/decisions/0307-active-ragdolls-walls-weapons-hands-and-varied-reactions.md)):
on by default since ADR 0578. The server's alone: [active.lua](active.lua.md) includes it past its client part and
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
  After a confirmed loss of support, only a completed replacement sample asks the native controller to
  forget old foot contacts. A lift-only adjustment leaves this request pending until a sample succeeds.
  All of it at once is 625 traces in one tick (2.2 ms in the PoC). That is for a body that has no ground, is within two
  cells of its edge or at another height (`W.NeedsNow`). Ground that only grew old, or whose edge comes near, is taken
  `W.ROWS` (5) rows a tick into a table of its own (`W.SampleSome`, `st.sampling`) and given to the module when it is
  whole; the two tables change places, so nothing is made anew. When what a body lay on breaks, all of it is taken again
  at once (`patch.broke`); the old one stays until then, since a body without ground counts as fallen. A body the engine leaves out of its steps
  (`st.muscle`: carried, lying, dying) needs none; it gets fresh ground where it is before the engine's next step
  (`U.End` in [active_muscles.lua](active_muscles.lua.md)). On the stage 39 to 46 % fewer traces for a carried or a lying
  body.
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
- **Water** (`W.Surface`, `W.DeepWater`, `W.Water`). A placed body uses the native
  water plane. A body simulated in Source uses [Life's per-part displacement](life_water.lua.md)
  and native fluid drag. The switch for swimming leaves passive flotation in place.
  A surface query searches upward until dry and refines the crossing under a roof.
- **Swimming** (`W.Swim`, `W.Shore`, `W.Exhausted`). Enter deep water at 0.8 of standing
  hip height and leave it at 0.45. Look for a reachable bank with a clear approach.
  Stroke cadence changes in bands. Steering, lift and the opposed impulses that rotate the
  trunk all follow the shared [remaining effort](life_drown.lua.md). When exhausted, stop
  the active motors and leave the body to Source. The downed path waits for supported
  recovery. A supported shallow exit can continue along the bank briefly.
  `W.EndWork` closes the previous demand on leaving the water, releasing a controller
  or ending a wade. With Life off, an active actor below full reserve checks for a
  clear airway and physical support every 0.4 simulation seconds. Holds and unsupported
  gaps give no credit. No separate timer or poll survives a complete recovery.
- **Stairs** (`W.Stairs`): the engine's roll down stairs by the engine's own rule, which its step leaves out for a
  body a host moves: ground more than `W.STAIRS_DROP` units lower `W.STAIRS_AHEAD` units ahead of a body that moves
  over `W.STAIRS_SPEED` along it; at once off its feet, at the `W.STAIRS_STEPS`-th look in a row on them; once a
  fall, looked for every `W.STAIRS_EVERY` seconds. Two things are this file's own: the ground has to go on down
  another `W.STAIRS_AHEAD` further on (a kerb is not stairs), and the roll ends after `W.STAIRS_END` looks in a row
  at which the body is slow or the ground ahead level (`st.rolling`).

Tested outside the game by [`tools/tests/hotloader_active_harness.lua`](../../../../../tools/tests/hotloader_active_harness.lua.md)
(scenarios `walls`, `glass`, `lift`, `variety`, `lasting`, `proposals`).

After a sharp slowdown, W.ImpactSurface returns the nearest support point, normal, entity, material and body index to the [landing calculation](life_landing.lua.md).
