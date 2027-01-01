# active_glide.lua

Each callback belongs to one binding and client instance. A replacement, teleport or dormancy ends
the old shift. An earlier timer cannot cancel a newer glide on the same entity. On takeover,
downward offsets respect the floor under the feet.

Client part of the Dynamic Active Ragdoll ([active.lua](active.lua.md)), `mmdhl.active.Glide`, there with the switch on or off: somebody
who is hit while running goes on where one sees it (ADR 0562).

A client draws an NPC about a tenth of a second late. The body that takes over from it, and the ragdoll the server makes of a dead one
(corpses kept), have no earlier place and are drawn at once where the NPC was when it was hit: one that ran at 200 inches a second
jumped 20 ahead from one picture to the next. On `MMDHLCharacterAppeared` with an NPC in `who.from` ([carrier.lua](carrier.lua.md)) the
way between the two drawn pelvises is taken (the NPC's as it was in the last picture: the server stops it as its body takes over, and
with that it jumps on by the tenth of a second it was late, seven inches of a walk), and for 0.18 s the body's bones are drawn that much shifted, less and less
(`BuildBonePositions`; the callback is taken off again). Nothing is done for less than 1.5 inches (who stood), more than 70 (who was
moved), an NPC this player does not see, and the ragdolls the game makes on this computer, which begin where the NPC was drawn.

| Name | What |
|---|---|
| `Glide.Begin(ent, from)` | Begins it; whether there was anything between the two |
| `Glide.Over(ent)` | Ends it |
| `Glide.Share(seconds)` | How much of the way is left |

Test: `glide` in [hotloader_active_harness.lua](../../../../../tools/tests/hotloader_active_harness.lua.md).
