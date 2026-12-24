# hotloader_absence_harness.lua

Runs the Model Hotloader's shipped `GetInstance`, `PresentationSuppressed` and `PresentationReleased` (cut out of
`mmdhl/carrier.lua`) with the whole `mmdhl/instances.lua` under LuaJIT, with natives that count the worlds they make and
destroy, and lets characters go out of the player's sight and come back.

Usage: `luajit tools/tests/hotloader_absence_harness.lua <mmdhl/carrier.lua> <mmdhl/instances.lua>`. It checks that

- a character keeps one world through ten corners, takes a pose in the first frame of each return and has its hair carried
  along;
- the world goes after a minute, and the minute begins with each absence;
- of six characters left behind all keep their worlds for ten seconds, then the four seen last, and no two go in one frame;
- a hide by the server, a removal and a cleaned map release at once, also out of sight, and a hide on this computer after
  five seconds as before;
- the body of a character that died out of sight takes its world over, carried to where the body lies;
- a new character whose carrier the natives still read is tried again in every frame, and after half a second like one that
  waits for anything else;
- only the first of a character waits a frame for its world: a second one, the ragdoll that takes the place of another, a
  corpse and a player have it at once.

Prints `PASS absence`; a failed check raises `FAIL <why>` (exit code 1). Writes no file.
