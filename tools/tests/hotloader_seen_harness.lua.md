# hotloader_seen_harness.lua

Runs the server's part of the Model Hotloader's `mmdhl/seen.lua` as shipped on a made-up game: NPCs that can be frozen, made not solid and
hidden, players who see a place or do not, a net message that goes to and fro by hand.

Usage: `luajit hotloader_seen_harness.lua <scenario> <the add-on's lua/mmdhl folder>`. Prints `PASS <scenario>`, or fails with what was
expected.

| Scenario | What it checks |
|---|---|
| `hold` | One that was just spawned waits, frozen, not solid and not to be hurt, until all who could see it have it on their screens; an answer from somebody who was not asked, or a second one, counts nothing |
| `no_answer` | After four seconds, or as many as the setting says, it goes on; at 0 it does not wait |
| `guest_without_it` | A player without the Model Hotloader's client side is not asked: near them alone a spawn does not wait, near others only for those who can answer (ADR 0584) |
| `who_does_not_wait` | Where nobody sees the place, and one that a body stands in for, dances, is dead, hidden, frozen or not solid |
| `after_a_quick_load` | An NPC and the body it was hidden for come back from a quick save without knowing of each other: she is seen, solid and awake again, the body goes; one that stands in for somebody now, and a library ragdoll, stay |
| `hidden_for_nobody` | An NPC hidden for a body that is gone is shown within half a second, said once; one that somebody else hides stays hidden |
| `buried` | Put into a wall or under a thin floor it is put where there is room on the player's side, before it waits; one that falls out of the world as well; whoever can stand where he is stays |
| `stairs_and_hills` | On stairs, a ramp and a steep one every spawn stays where it was put, lifted until its box is free; what drops through the hill is put back up, what a lift has taken down is not; none is lifted onto a ceiling; one under a hill comes up on the side the player sees, none is put into the room under it |
| `scripts_and_orders` | One in a map's scene is not held; one that was sent somewhere in the tick of its spawn goes there after its wait |
| `at_rest` | No timer runs when there is nobody to look after |

The client's part: [hotloader_handover_harness.lua](hotloader_handover_harness.lua.md), scenario `watched`. Run by
[test_hotloader_seen.py](test_hotloader_seen.py.md).
