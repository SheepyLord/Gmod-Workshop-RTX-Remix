# seen.lua

Nobody alive is ever invisible (ADR 0562). Both realms, `mmdhl.seen`.

**A character that was just spawned waits until it is drawn.** A model that the game has not loaded yet takes up to two
seconds to come, and a soldier walked about, fired and could not be seen all that while. The server holds it (frozen, not solid,
not to be hurt) and asks the players who could see the place; each answers in the frame in which it has it on the screen. When all
of them have, or after `mmdhl_spawn_wait` seconds (4; 0: no waiting), it goes on. Only players
with the Model Hotloader's client side are asked, and one whose files are still on their way answers at once (ADR 0584): near a guest without it
every character had stood still for the whole time. Nobody waits where no player could see it,
nor does one that a body stands in for, that dances, that somebody hides, froze or made not solid, or that a map's own scene has. One
that was sent somewhere in the tick of its spawn goes there afterwards.

**Whoever was put into a wall or under the floor is put where there is room**, before it waits, and so is one that falls out of the
world later (`Seen.Right`). The NPC tab sets a character 32 inches before what the player looks at and lets it drop: before a window,
on a floor that is thin, it went through the floor and fell for ever, alive, armed and hated by nobody who could see it. The place is on
the floor over it, else 24 inches at a time toward the nearest player, and only where he can see it (under a hill of terrain there is
room and a floor as well). A stair's next step and a steep slope are no wall: only its middle is asked for, from the height of a step
up. The body that stands in for an NPC is looked at in the same way ([active.lua](active.lua.md)).

**On a slope it is set down with its whole box** (`Seen.Settle`), in the tick of its spawn. The library's button sets a character down
by its middle; a corner of its box is then in the hill or in a stair's next step, and the drop that an NPC's own beginning makes, a
tenth of a second later, goes through the terrain to whatever is under it: on gm_construct to a floor 700 inches below. So it is lifted,
at most 60 inches and never through a ceiling, until its box is free, and set on the ground as the game would; beside a wall, with a
corner of its box in it, it goes a step off (6 to 18 inches), or it stood there and could not walk. For its first two seconds
it is looked at again: when what it stood on is over it, it is put back up.

A thaw is given only to one that is frozen by then: seen before its first thought it never was, and a thaw nobody needs stays with an
NPC and ends its next freeze.

**The watch**, four times a second. On the server, for ten seconds after a spawn and for good after the engine has had
somebody (`Seen.Watch`, called by [active.lua](active.lua.md)): an NPC that is hidden for a body that is not there any more, or marked
as if one stood in for it, is shown, solid and awake again; one that waits while its body stands in for it, and is awake, is frozen. On a client (`Seen.Look`, called by
[instances.lua](instances.lua.md) before each frame's picture is prepared, for whoever is here): an NPC, or the body that stands in
for one, that is sent, hidden by nobody and has nothing drawn of it for 0.2 s has whatever keeps it from a picture taken away
(given away to somebody who does not show it, thought not to be sent, told to wait). Either is said on the console, once for
each cause: `[Model Hotloader] NPC [12][npc_combine_s] was alive and not to be seen (its picture given away): put right.`

**Another add-on that hides what is far off leaves characters out** (ADR 0575; client). Draconic Base (Workshop 1847505933) keeps a list, `DRC.AggressiveCulls`,
and hides, in its `Think`, whoever is on it and further than 447 inches from the player when the line from it to a point 43 inches over his feet
meets the world (his eyes see it over a sill, a parapet, an edge of the ground; while he sits in a vehicle the line never meets him), and all beyond 4,470 inches; another add-on (3489442808) puts every entity with
three or more materials on it that is no NPC. An enemy is an NPC until it is hit, and then its body is a ragdoll: it was gone before
his eyes until it had got up again, and so was everybody who died there. `Seen.OffTheList`, before each picture is prepared
([instances.lua](instances.lua.md)), takes whoever is ours off that list with the function that add-on has for it
(`DRC:SetAggressiveCull(entity, false)`, which shows it again once). It looks at the length of the list, and through it when that has
changed, when a character is set up and four times a second. Nothing of theirs is changed, the game's own ragdolls stay on the list,
and without that add-on nothing is done. `mmdhl_keep_drawn` 0 (a client's own setting, 1): characters are hidden like everything else.

| Name | What |
|---|---|
| `Seen.Hold(npc)`, `Seen.Release(npc, why)` | server: begins and ends a spawn's wait |
| `Seen.Settle(npc)` | server: sets one that was just spawned on the ground under it with its whole box; `npc.MMDHLStood`: where |
| `Seen.Right(npc)`, `Seen.Place(npc)` | server: puts one right that is in a wall or outside of the world; the place for it |
| `Seen.Watch(npc, seconds)` | server: looks after somebody, for good without `seconds` |
| `Seen.Look(entities)` | client: one look at everybody who is here, at most four a second |
| `Seen.OffTheList(again)` | client: takes characters off another add-on's list of what is hidden far off; how many |
| `Seen.Drawn(ent)` | client: whether anything of it is on the screen |
| `npc.MMDHLUnseen` | true while it waits: [active.lua](active.lua.md) takes no such one, [active_will.lua](active_will.lua.md) sends no such one to attack |

One net message, `mmdhl_seen`: the server's question (entity index, creation id), a client's answer (entity index). An answer counts
only from a player who was asked, once. The server's timer lives while there is somebody to look after, the client's `Think` hook
while a question is open.

Tests: [hotloader_seen_harness.lua](../../../../../tools/tests/hotloader_seen_harness.lua.md) (the server),
[hotloader_handover_harness.lua](../../../../../tools/tests/hotloader_handover_harness.lua.md), scenario `watched` (the client).

After the game's own quick load (F7 stores what is there, F8 gives it back) an NPC that was hidden for its body and that body are both there, and nobody knows that
the two belong together: the body (`MMDHLStandsIn`, and nobody has it) is removed, and the watch shows her, solid and awake, within half a second. Read in the game's
own files and proven on the bench; no quick load was made in a game.
