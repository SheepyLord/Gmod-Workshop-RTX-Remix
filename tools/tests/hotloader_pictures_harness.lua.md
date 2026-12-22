# hotloader_pictures_harness.lua

Runs the Model Hotloader's shipped `mmdhl/pictures.lua` in both realms of one generated listen server under LuaJIT. Loading
a picture moves a clock by what it costs in the game, so the longest frame can be read.

Usage: `luajit tools/tests/hotloader_pictures_harness.lua <mmdhl/pictures.lua> <scenario> [<mmdhl/ui.lua>]`

| Scenario | What it checks |
|---|---|
| `spawn` | 65 pictures that cost 1.2 seconds in one call come one large one a frame; the next character of the model waits for nothing |
| `disk` | no picture is loaded while the natives still read the archive beside the game, for ten seconds at most |
| `limit` | a client that does not answer holds a character up for six seconds at most, counted from when everything else is ready; a player who left for none |
| `absent` | a client without the model, one that cannot read it and words that are no model: an answer at once, or no question |
| `flood` | of any number of models asked for at once eight wait, and only the asked player's answer counts |
| `preview` | of the characters he clicks through in the library only the one he stays at is loaded to the end; a character that is to come goes first |
| `library` | the library window's own lines, cut out of `ui.lua`: a character is described and drawn once its pictures are there |
| `npc` | the NPC tab's character comes a moment later, where the player pointed; everybody else in the same call as ever |

Prints `PASS <scenario>`; a failed check raises `FAIL <scenario>: <why>` (exit code 1). Writes no file.
