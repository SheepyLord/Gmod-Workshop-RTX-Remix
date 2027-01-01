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
a living NPC's to the body that stands in for it and back. A player's goes to their corpse when their health is gone:
`Alive()` still says yes for some 90 ms on a client, and the corpse, given a world of its own meanwhile, was drawn beside the
dead player. An entity that gets a world this way is no longer marked
as one that gave its world away: should it lose this one, it makes its own again.

Every world that is made, handed over or released is noted for the hooks that say who is here
([carrier.lua](carrier.lua.md#who-is-here-adr-0529)); they run at the end of `mmdhl.UpdateClientInstances`, before the
frame's poses are taken, so what a listener gives a new character is in its first picture.

## Out of the player's sight

A character the server stops sending, because the player went round a corner or into another room, keeps its world:
everybody for `mmdhl.AwayAll` (10) seconds, and after that the `mmdhl.AwayMost` (4) he saw last, until a minute is over
(`mmdhl.PresentationReleased` in `carrier.lua`). Meanwhile nothing of it is posed, simulated or drawn
(`MMDHLAwaySince`, [native_render.lua](native_render.lua.md)). When it is sent again it takes a pose in the same frame and
`mmdhl.MarkTeleport` carries its hair and clothing to where it is now; further than 128 units away they start from rest, as
before. The body of somebody who died out of sight takes the kept world over in the same way.

A hide by the server, a removal, a cleaned map and the end of the map release at once, seen or not. A hide on this computer
alone keeps its five seconds.

## Full client updates

Garry's Mod also reports `EntityRemoved` during a full client update.
The named removal callbacks do not receive its second argument. The client
therefore owns the presentation and its visual proxy together through the
full-update-aware hook. A matching networked actor keeps the native handle
and its animation, expressions and local effects during a renderer switch.

Before a transfer or the next picture, recheck the affected entities against
their original creation ID, generation, model, asset, rig and attachment.
Read the current network fields even when a previous lookup occurred in
this frame. A missing, mismatched or replaced binding releases its old
resources. A single 150 ms fallback per pending batch also drains character
notifications when the client has stopped drawing. Ordinary dormancy and
temporary NPC handoffs retain their own clocks. `Think` and some draws come
before that picture: [native_render.lua](native_render.lua.md) asks
`mmdhl.CheckPresentationRefresh(ent)` before it uses anything of an entity.

One drawing proxy belongs to one world. A record that is made anew takes the
live one along, and a transfer finds the giver's by its record and releases
what the receiver still had. An NPC takes a world only from a ragdoll, never
from another NPC that the former occupant of its entity index named.

An invalid entity can no longer be queried. The attachment retains its
original Lua storage until release. If that storage still names the retired
handle, clear the cached presentation fields directly so a returning owner
cannot submit the destroyed handle to the renderer. A reassigned table
keeps the replacement's fields.

The [refresh tests](../../../../../tools/tests/test_hotloader_refresh.py.md)
cover both callback orders, disappearing owners, re-entry and index reuse.

## Whoever is alive and in sight is drawn

An entity that gave its world away makes none of its own while whoever has it shows it (a corpse, or the body that stands in for
a living NPC). `givenAway` asks for that each time, and the mark ends with it: an NPC that was itself again out of a player's
sight, or whose body's world had been let go, used to come back alive, armed and never drawn. Lent to a body and no longer
stood in for, it has a world at once; else after 0.2 s, in which the news of its own end may come.

A corpse has its dead one's world from the moment the game says whose it is, while that one is still shown: hair and clothing go
on, and nothing is made. It names the life it comes from by its number (`MMDHLFormerGeneration`): no two lives have the same one
([carrier.lua](carrier.lua.md), `mmdhl.NewGeneration`), so an old corpse that comes into sight again takes nothing from whoever has
the entity number of its dead one now. A body that stands in for a living NPC has its world only while the NPC says so (a hidden
one that had not heard of the hand-back took it again), and none is given to an entity that is not shown. The body of a living
NPC keeps its world for 0.9 s after it was hidden, and one that comes in the place of an NPC that is still shown waits a
quarter of a second for that one's world (`waitsFor`): what tells of the two can come some frames apart.
A body the server has just made is sent before it is in its own pose (`MMDHLUnposed`, said by [active.lua](active.lua.md) until the
game's first physics step with it has been, a tick or two): drawn then, it stood there for one picture as its model is spawned, turned
by 90 degrees and with its arms out. Until then, 0.15 s at most, whoever it comes from is drawn.

Two carriers of one character that differ only in joints, hulls and masses are shown by one world (`sameBones`).
[`test_hotloader_handover.py`](../../../../../tools/tests/test_hotloader_handover.py.md) runs all of it.

## Whose files are on their way

On somebody else's server a character's files may not be on this computer yet
([ADR 0584](../../../../../docs/decisions/0584-a-guest-fetches-the-characters-that-stand-there.md)). `mmdhl.AttachPresentation` then says `'files'` and asks
[sharing.lua](sharing.lua.md) for them with the entity, four times a second while it is in sight, so that the nearest comes first. Meanwhile the
engine would draw its red ERROR sign: the entity's `RenderOverride` draws nothing (another add-on's own stays), `MMDHLComing` is set, and
`HUDPaint` writes the name there, up to 2,500 units and where nothing is in between, with a bar while it is fetched, or that it waits, or why
it was refused (`mmdhl.ComingLabel`). For the host of a game all is as before.

[Face Poser](faceposer.lua.md) can temporarily use unit scale for the held expression when the original
flex scale was smaller. In this case only the captured channels use the current Face Poser scale. The other
weights still use the original scale. The mask is cached on the entity when its networked snapshot changes,
including for guests who arrive later. There is no extra network read or allocation during frame synchronization.

## Repeated bodies in multiplayer

The shared-rig request and its progress label use the same resolved key as
the visible instance. Repeated multiplayer spawns can therefore follow the
existing approved-file path when a rig field was omitted.
