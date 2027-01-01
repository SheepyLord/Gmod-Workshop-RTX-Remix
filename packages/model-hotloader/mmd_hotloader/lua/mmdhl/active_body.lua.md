# active_body.lua

`B.NPCPhysics(c, rig)` resolves the physical carrier used for an NPC takeover from the character’s saved fit. It is made in the background (`native.RequestAsset`, since the module fits only a model the server has at hand and nobody loads one for the NPC tab; then `native.RequestCarrierFit`), asked for as soon as a player is near the character, a part each time (its manifest, then its files) and once for all characters of a kind (`B.fits`); until it is there, and when it cannot be made, the body gets the character's own carrier. The second value is true while it is being made: shapes wait for it. Sandbox NPC entries created with an older rig can therefore use the same joint limits and collision profile as Bring to life. `B.Shapes` retains the convex faces used to check clearance before enabling a pair.

The shape cache requires complete finite XYZ coordinates for every hull point.
An unreadable point makes the hull unavailable to the controller.

The joints of a character from the library are built at its spawn, for which [server.lua](server.lua.md) asks [anatomy.lua](anatomy.lua.md)'s `SpawnPhysics`. This file, loaded after it, adds the wide shoulders to that answer (`M.WithShoulders`, [active_model.lua](active_model.lua.md)) for the roles `citizen` and `combine` while the switch is on; a range the player set stays, and every other spawn gets exactly the answer it got before. `anatomy.WithoutHardLimits`, which the physics editor asks before it shows or saves a profile, takes these ranges off as well. A character spawned while the switch was off keeps its shoulders until it is spawned again.

The Dynamic Active Ragdoll's body shapes
([ADR 0305](../../../../../docs/decisions/0305-active-ragdolls-body-shapes-and-get-up.md)): the server's, and only
while the switch is on. [active.lua](active.lua.md) includes this file past its client part and calls it; nothing
here runs by itself, and the file is never sent to a client.

A character the engine moves, or a living one that carries shapes, has 18 colliders in the game's physics: one for
each body of its carrier's ragdoll, of that body's own shape (the hull the importer made, from the rig's
`bodies[].hull`). They exist because nothing else in the game can stand in for a character's body in the physics:
an NPC collides as one box, and the ragdoll that shows an engine-driven body is placed, not simulated.

- **The class:** `B.Register()` makes `mmdhl_active_part` known to the game, once, when the switch first goes on
  (while it is off the game has no such class). A shape is never sent to a client (`TRANSMIT_NEVER`), never found
  by a trace (`ENT:TestCollision` answers nothing: bullets, tools and the physics gun meet the NPC or the ragdoll
  that is seen), not duplicated, not the physics gun's or the gravity gun's, and left out of the Hotloader's scene
  capture (`MMDHLSceneExcluded`). Its `PhysicsCollide` queues what touched it in `B.touches` (the set, the shape's
  number, the other entity, its mass, the speed the two met at, where, and the other's velocity before and after),
  at most `B.MOST_TOUCHES` (96) between two ticks; `active.lua` takes and empties the list.
- **`B.ShouldCollide(a, b)`** (the `ShouldCollide` hook while the switch is on; the game asks it only for pairs with
  a shape in them): the map and brush entities that do not move by physics never meet a shape (they are the
  engine's own ground); a set's shapes pass each other (they overlap at every joint); two sets meet only when one
  of them is the engine's. A pane of the glass add-on is the engine's too
  ([ADR 0307](../../../../../docs/decisions/0307-active-ragdolls-walls-weapons-hands-and-varied-reactions.md)):
  a wall of its world until the body breaks it ([active_world.lua](active_world.lua.md)); a shape that met the pane
  itself would crack it part by part, by the glass add-on's rule for props. Nor does a shape meet a weapon: one
  that lies on the ground is kicked about by a walking character's shapes (an NPC that went for the pistol it had
  dropped kicked it away with its own foot). Everything else is left to the game.
- **`B.Shapes(rig)`:** a rig's 18 hulls as the physics takes them (points, bounds, the middle of the bounds and the
  middle one of their three half sizes, a part's reach toward what it meets side on), once per rig; nil and the
  reason when a body has no hull of four points or more. `B.Forget()` drops what is remembered.
- **`B.Make(owner, rig, masses, place)`:** a set of 18 shapes for `owner` (the NPC, or the ragdoll brought to
  life: they go when it goes), each where `place(i)` says body `i` is, weighing `masses[i+1]` kilograms (the
  module's `Masses`: the engine's parts that ride with that body; within 0.1 and 500). The shapes have no physics
  yet. `B.Rehome(set, owner, was)` gives a set another owner (a living character's shapes go on with its body when
  it dies), `B.Whole(set)` says whether every shape is still there, `B.Remove(set)` removes them.
- **Two modes** (`B.SetMode(set, mode)`), built a few a tick by `B.Work(set)` (`B.PER_TICK`, 4: a shape's physics
  is made again when its mode changes, 1.4 ms each in the PoC; shapes still of the other mode are out of the
  physics until then):
  - `shadow`: each follows a bone of a living NPC that plays its own animation, as a physics shadow
    (`B.Follow(set, npc, bones, dt)`). Two shadows never collide in Source, so these leave players and other NPCs
    to the NPC's own box;
  - `plain`: an ordinary body without gravity or drag. Each tick `B.Send(set, cmd, pose)` gives it the velocity and
    spin that take it to where the engine has its body (the module's `Drive`), or puts it there when it is too far
    off; `B.Read(set, out)` reads what the game's physics made of it since (place, angles, velocity, spin; zeros
    for a shape that is not built or is parked), which the module's `Feel` turns into pushes on the engine's body.
    Measured in the PoC: with nothing in the way such a body ends every tick exactly where it was sent, at exactly
    the velocity it was given.
- **`B.Park(set, parked)`:** out of the physics for a while, and back: a body that lies as the game's own ragdoll
  collides by itself, and a living character with nothing near that moves needs none. **`B.Resume(set, npc, bones)`:** back again, each shape put
  where its bone is now. **`B.Centres(set)`:** each shape's centre of mass in its own frame (54 numbers), for the
  module; given once, and again after a rebuild.

From the fourth round ([ADR 0310](../../../../../docs/decisions/0310-active-ragdolls-a-driven-ragdoll-and-lasting-states.md)): `B.Follow` takes a `lead`, how far the NPC has moved since its
bones were made, and puts each shadow that far ahead of its bone; and `B.ShouldCollide` answers for a ragdoll the
game's physics moves for the engine (`MMDHLHosted`) too: it passes the glass add-on's panes, which are the engine's
walls and break by the body's weight, and weapons on the ground.

Tested outside the game by [`tools/tests/hotloader_active_harness.lua`](../../../../../tools/tests/hotloader_active_harness.lua.md),
scenarios `body_shapes` and `proposals`.
