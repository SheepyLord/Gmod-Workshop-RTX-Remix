# hotloader_absence_harness.lua

The simulated client reports real removal and full updates separately.
The refresh case keeps the same creation and binding, then checks that
the character registry and native world both remain unchanged.

Runs the Model Hotloader's shipped `GetInstance`, `PresentationSuppressed`, `PresentationReleased` and the character hooks
(cut out of `mmdhl/carrier.lua`) with the whole `mmdhl/instances.lua` under LuaJIT, with natives that count the worlds they make and
destroy, and lets characters go out of the player's sight and come back.

Usage: `luajit tools/tests/hotloader_absence_harness.lua <mmdhl/carrier.lua> <mmdhl/instances.lua>`. It checks that

- a character keeps one world through ten corners, takes a pose in the first frame of each return and has its hair carried
  along;
- the world goes after a minute, and the minute begins with each absence;
- of six characters left behind all keep their worlds for ten seconds, then the four seen last, and no two go in one frame;
- a hide by the server, a removal and a cleaned map release at once, also out of sight, and a hide on this computer after
  five seconds as before;
- the body of a character that died out of sight takes its world over, carried to where the body lies (bodies and corpses are ragdolls
  here as in the game: an NPC takes no world from another NPC);
- an NPC that dies without a body ever having stood in for it leaves its world to its corpse while it is still shown: nothing is
  made, nothing destroyed; and a body takes none from somebody whom nobody stands in for;
- a new character whose carrier the natives still read is tried again in every frame, and after half a second like one that
  waits for anything else;
- only the first of a character waits a frame for its world: a second one, the ragdoll that takes the place of another, a
  corpse and a player have it at once.

- on somebody else's server, a character whose files are not here yet (ADR 0584) is asked for with who stands there, two to six times a
  second, and nothing of the engine's ERROR sign or a stand-in is drawn; its label says who it is and how much of it is here, that it waits,
  or why it was refused; with its files it is drawn, another add-on's own drawing is left alone, a player who
  wore one and is an ordinary one again is seen, a hidden one is not asked for, and in a
  game this player hosts all is as before.

Throughout it reads what the character hooks tell a client (ADR 0529):
a player's death (their corpse takes the world over while `Alive()` still says yes), a dancer whose owner comes late, a world
handed on twice in one frame, or back and forth, and a new one, which comes from nobody,
one appearance through ten corners, gone and back after minutes or a hide by the server, a corpse that names whose world it
took over and comes before that one goes, a change with what was, nothing while nothing happens and nothing for a full
update that brings everybody back. Every event has to name the world its entity has at that moment.

Prints `PASS absence`; a failed check raises `FAIL <why>` (exit code 1). Writes no file.

The fixture loads the actual carrier rig resolver before the presentation
interval. It exercises a known actor returning to view and the original
missing-rig case. The existing construction, timing and removal checks remain.
