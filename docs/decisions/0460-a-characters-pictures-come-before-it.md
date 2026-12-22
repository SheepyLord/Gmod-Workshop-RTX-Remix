# 0460. A character's pictures come before it, and its world outlives a corner

- **Status** Accepted 2026-12-22, on the branch `textures-for-main`. The first part is what
  [0458](0458-what-is-done-in-the-frame-a-character-appears.md) left open, the second and the third came out of a code review.
- **Scope** The Model Hotloader's Lua and natives, and the render guard's list of the package's files. No loader or runtime
  change.
- **Changes a rule** of the hotloader: an imported character that the server stops sending no longer loses its instance at once.

## Context

**When an imported character comes for the first time** the game stood still for a second or two. The host makes its model
known to the game with `util.PrecacheModel`, and in that one call the game loads every texture of the model. Measured in a
game, the call took 1,131 ms for a character with 400 MB of textures and 1,884 ms for one with 779 MB. With the textures
loaded before, it took 3 and 4 ms. The textures are uncompressed, up to 4096 by 4096.

**When one comes back into sight** it was made again. Whoever goes round a corner or into another room leaves the part of the
map from which the server sends a character. The hotloader took its instance apart in that moment, and made it anew in the
frame in which it came back, with hair and clothing that hung as if it had just been called.

**A race went out with 0458.** Since then the thread that loads a model also lays out its vertices, and used the workers of the
frame for it. When a player sets the number of those workers, the game's thread replaces them and waits for no load. Had both
fallen into the same few milliseconds, the game would have ended. Nobody has reported it.

## Decision

1. **The clients load a character's textures before the character is made**, one large one a frame and small ones together,
   while the model is read and fitted anyway. The host waits for the client of whoever asked for it, for six seconds at most
   once everything else is ready. It is the same loading at another time: the textures are the ones the character is drawn
   with, in full size.
2. **This holds for the library, the NPC tab and the creator tool.** `Spawn_NPC` of the Sandbox gamemode makes its NPC in one
   call. For a character whose textures were not loaded on this map the call comes a moment later, with the place where the
   player pointed when he clicked. Every other NPC comes in the same call as before.
3. **The previews of the library and of the bodygroup window begin when the textures are there.** For many players the stop came
   with the first click in the library. Of the characters somebody clicks past only the last one is loaded to the end, and a
   character that is to come goes first.
4. **A thread of the natives reads the archive with the textures first** (`PicturesRead`), so that the game finds it in memory.
   That matters on a slow disk.
5. **A character out of the player's sight keeps its instance:** everybody for ten seconds, and the four he saw last for a
   minute. Nothing of it is posed, simulated or drawn meanwhile. When it is back it takes a pose in the same frame, and
   its hair and clothing are carried along.
6. **What has to go at once still does**, in sight or not: a character that is removed, that the server hides, that a cleaned map
   or the end of the map takes away. Of those that have to go after ten seconds one goes a frame.
7. **The thread that loads a model lays out its vertices alone** (`layOutVertices`). That takes 23 to 35 ms there instead of 5
   to 9, and none of it is the game's thread.

**Rejected:**

- Showing a character at once with small textures and changing them later: it would change its look while it stands there.
- Loading textures on another thread: Lua has no way to do it, and the game's own loader runs on its thread.
- Keeping every instance until its character is removed: a map can hold more characters than a computer has memory for.
- Going on to pose a character out of sight ten times a second, as the hotloader does with one behind the player. The server
  tells the client nothing about it, so there is nothing to pose.
- Waiting for loads when the workers are replaced: `physics_settings.lua` sets their number at every map start, for everybody,
  and each start would wait until its models are loaded.

## Consequences

- **Timed once**, in one start of a copy of the public build with the package of the third upload and this branch's Lua files, the
  old way and the new way in turn, each with characters that had not been there before. One or two other games ran and the
  processor was at 100 %, so these are no times of a quiet computer:

  | A character with | 400 MB, old way | 375 MB, new way | 779 MB, old way | 773 MB, new way |
  |---|---|---|---|---|
  | `util.PrecacheModel` | 1,131 ms | 4 ms | 1,884 ms | 3 ms |
  | longest frame | 1,241 ms | 329 ms | 2,091 ms | 323 ms |
  | frames over twice the median and 8 ms, together over the median | 1,728 ms | 1,730 ms | 4,586 ms | 3,656 ms |
  | from the request until it stood there | 7.5 s | 4.7 s | 15.0 s | 9.3 s |

  In the library window, two characters with 295 MB each: longest frame 801 ms in the old way and 311 ms in the new one, the
  preview 2.3 and 3.3 s after the click.
- **One texture is what still stops the game**, for as long as the game needs to load it: up to 303 ms for one of 4096 by 4096
  on that busy computer. The work in all is the same; it no longer comes in one piece.
- **The new natives, in a start of their own** with one other game running and the processor at 32 to 63 %: a character with 645 MB
  of textures came in 4.2 s with a longest frame of 115 ms and 79 ms for its largest texture. The archive was read ahead, and the
  workers were replaced 948 times while two characters loaded. The preview of one with 295 MB came 1.6 s after the click,
  longest frame 93 ms.
- **Ten corners** with two characters, the player put 590 units away and back: with the old rule two instances were taken apart
  and made each time, with the new one none. The frames of the return added 98 ms over the median in the middle of five
  returns before, 53 ms in the middle of seven after. What is left in them was not looked into. A character removed while it
  was out of sight lost its instance within a second.
- The process's memory showed no difference between two instances kept and two let go. It grew by 50.66 MB with every jump of the
  player, with either rule. That is the renderer's radiance cache at a camera cut and not part of this change
  ([RESEARCH](../RESEARCH.md#what-a-camera-cut-costs-in-video-memory-2026-12-22)).
- **Not covered:** characters that a save or a duplication brings, and a player who changes to an imported player model. There
  the game loads all textures in one call as before.
- Changed natives: `gmcl_mmdhl_win64.dll`, `gmsv_mmdhl_win64.dll`, `mmdhl_runtime_win64.dll` and `mmdhl_worker.exe`
  (`source/loading-thread.patch`). With older natives the Lua leaves the reading ahead to the game.
