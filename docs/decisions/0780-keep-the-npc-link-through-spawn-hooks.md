# 0780. Keep the NPC link through spawn hooks

31 December 2026 UTC · Package only

[The first contact](0777-set-the-npc-owner-before-spawning-its-body.md)
needs an engine owner before the temporary ragdoll spawns. An add-on
can clear that owner during spawn or mirror a player's prop protection
record into the same field.

Keep the early assignment. After activation and the existing protection
callback, check that the carrier and NPC still exist. Restore the engine
link if it changed. This preserves the previous relationship for ground
traces and contact filtering. The player creator and the prop protection
owner remain separate. A hook that removes the carrier ends the attempt.

[The controller fixture](../../tools/tests/character_control.lua.md)
uses two different players for the creator and protection records.
The cases cover normal hooks, a cleared link, a mirrored player and
removal at either stage. A live server with a particular third-party
protection add-on needs a separate integration check.
