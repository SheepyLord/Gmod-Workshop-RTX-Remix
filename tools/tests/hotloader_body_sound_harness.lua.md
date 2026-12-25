# hotloader_body_sound_harness.lua

Runs both halves of the Model Hotloader's body sounds (`mmdhl/life_sound.lua`) under LuaJIT with the game's API stubbed: a server and a client in
environments of their own, joined by one wire that checks every number's bits and that each message is read to its end.

Usage: `luajit tools/tests/hotloader_body_sound_harness.lua <scenario> <lua/mmdhl folder>`

| Scenario | It checks that |
|---|---|
| `surfaces` | every surface of the game has a ground, words in unknown names count, silent ones stay silent |
| `contact` | a quiet contact costs one look at its speed and no engine call; a hard one tells the life layer its speed along the normal; against herself only a slap is heard; glancing, silent and wet contacts |
| `choose` | of a body that lands flat three limbs are heard, the heaviest first, in one message; what is too soon is left out; nothing is kept |
| `mute` | the game's flesh thud is silenced within a unit of where one of ours struck in the last second, also of thirty that land together, and nobody else's; a flesh sound that names her is somebody's own; nothing is silenced while a guest has no sounds |
| `slide` | a loop is told when it starts, changes, and ends; not asleep, not far away; ten bodies share the turns |
| `steps` | a citizen's lines and a soldier's sentences are silenced for whoever has a voice, and told to the life layer; the feet of a body the ragdolls' engine moves; heels and bare feet on the client |
| `splash` | a body that falls into water is heard once, at the surface, unless RTX Water says it itself |
| `rest` | no hook, timer or callback without a body or without the life layer; the setting, or a missing archive, ends the sounds alone: a landing is still told, the game's lines are still silenced |
| `client` | which file at which loudness; never the same take twice; the weight under a hard fall; skin or cloth; one loop a body, kept over a stop; at most two first plays in a frame; both feet on the ground under her handed over ahead and heard first; shallow water left to RTX Water; a server that does not know the Hotloader |
| `corpse` | a corpse that only this game has, or a dead player's body, is weighed and heard here, its thud silenced, its fall into water heard; the setting reaches it while it lies there; nothing goes over the net and nothing stays |
| `voices` | the voices' table without and with the sounds; an earlier choice is found by the character's file name, the latest first |

Prints `PASS <scenario>`; a failed check raises `FAIL <scenario>: <why>` (exit code 1). Writes no file.

The client and breath scenarios cover quiet nearby limb contacts, voice continuity when a character changes bodies, and breath samples that fit a short stroke. Nothing is played through an audio device.
