# instances.lua

The client uses this module to attach, transfer and release native presentations
and to synchronize expressions and manual bone poses. A released instance drops
its reusable capture matrices and visibility state. The next instance on that
entity starts with fresh state. Each presentation reads the current flex scale
and weights, including expressions inherited by a player-model copy.
The flex and network getter methods are resolved once for that presentation.
The next presentation picks up any replacement methods or new weights immediately.

`mmdhl.TransferPresentation` hands a drawn model's world from one entity to another: a dead actor's to its corpse,
and, for the Dynamic Active Ragdoll ([ADR 0303](../../../../../docs/decisions/0303-active-ragdolls-with-delirium-physics.md)),
a living NPC's to the body that stands in for it and back. An entity that gets a world this way is no longer marked
as one that gave its world away: should it lose this one, it makes its own again.

## Out of the player's sight

A character the server stops sending, because the player went round a corner or into another room, keeps its world:
everybody for `mmdhl.AwayAll` (10) seconds, and after that the `mmdhl.AwayMost` (4) he saw last, until a minute is over
(`mmdhl.PresentationReleased` in `carrier.lua`). Meanwhile nothing of it is posed, simulated or drawn
(`MMDHLAwaySince`, [native_render.lua](native_render.lua.md)). When it is sent again it takes a pose in the same frame and
`mmdhl.MarkTeleport` carries its hair and clothing to where it is now; further than 128 units away they start from rest, as
before. The body of somebody who died out of sight takes the kept world over in the same way.

A hide by the server, a removal, a cleaned map and the end of the map release at once, seen or not. A hide on this computer
alone keeps its five seconds.
