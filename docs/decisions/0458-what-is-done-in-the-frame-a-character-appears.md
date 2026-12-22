# 0458. What is done in the frame a character appears

- **Status** Accepted 2026-12-22, merged from the branch `speed-for-main`. Found while the time of a game with characters in it was
  measured for later work; everything here helps a player who has only the released package.
- **Scope** The RTX fixes' Lua, the companion's Lua, the Model Hotloader's Lua and natives. No loader or runtime change.
- **Changes a rule of** [0088](0088-imported-character-eye-whites.md) (how a cached copy of a face texture is named and
  checked) and [0245](0245-mmd-hair-and-clothing-leave-out-what-nobody-sees.md) (how soon a change of what can be seen
  counts).

## Context

When an imported character appeared for the first time in a session, the game stood still for a moment. The game's
thread was sampled 500 times a second in a session with two characters, of 15 and 16 materials and with 101 MB each of
textures larger than 512 pixels. The computer was busy with other work, so these are the times for which the thread
really ran. A quiet computer should need less; nobody has timed it on one:

| Frame | Ran for | Of that |
|---|---|---|
| right after the character appeared | 241 ms, 195 ms for the second one | 159 and 166 ms: the RTX fixes' check for textures of a single colour. For each material its module reads and copies the whole texture, 162 and 168 MB in all, then finds that it has more than the 512 pixels the check wants |
| the frame after that | 118 and 105 ms | 80 and 84 ms: the garbage collector, for 17 MB of Lua strings. A face texture was read three times to name its copy with steady eye whites and to compare the two |
| the first question about the model | 110 ms | its description, written as text in the game's thread |
| the first instance | 40 to 53 ms | about 25 ms: two layouts of its vertices |

The solid colour check runs over a map's materials too: 140 ms in two frames after gm_construct had loaded.

In every frame with a character, Lua made 22,000 calls into the engine. 1,900 of them asked an entity for its class, once
for each bone that anybody read. 600 measured how fast the bones of two characters moved, which decides nothing while
they stand near the player.

## Decision

Work in the frame of an appearance is done before it by another thread, done once, or not done.

1. **The check for a single colour asks the loaded texture for its size first.** A loaded texture is never larger than its
   file, so nothing goes unchecked that the module would have looked at.
2. **A face texture is compared by samples.** The copy is named by a fingerprint: the texture's name, which the hotloader
   takes from its image, its size, its header and 16 samples of 4 KB. A session that finds the copy reads 135 KB instead
   of three times the file. A new copy is written in pieces of 256 KiB, one a frame, and gets its name when it is whole.
   ADR 0088's other rule stays: a file that is not what its name says is neither used nor overwritten. Copies named the
   old way stay until the cache's limit removes them.
3. **The thread that loads a model finishes it.** It writes the description and, on the client, both layouts.
4. **Loaded models that nobody uses have two limits:** eight with 32,768 vertices or more, and 262,144 vertices for all
   smaller ones, where it was eight of any size. Something small no longer pushes out a character that would then have to
   be read again. What is dropped is taken apart by the background threads.
5. **A rig is written to text once and a description decoded once**, not for every further character of the same model
   and every one that comes back into view.
6. **In every frame:** an entity is asked for its class once, not once a bone. The speed of the bones is measured only
   where a character would get less physics than everything; the first frame there still gives it everything. The answer
   to whether a material's name means the white of an eye is remembered. It was worked out for every material once a
   second, 8,000 calls in one frame.
7. **What nobody can see is found more slowly, except when the no-draw flag says it.** That flag, the usual way to hide
   something, counts at every capture of the scene for hair and clothing. The other nine questions of ADR 0245 are asked
   at first sight and then at every eighth to eleventh capture, so such a change counts within a sixth of a second.

**Rejected:** a limit of 2 ms a frame for the fixes' conversion of game materials, which looked like the cause of the long
frame until the thread's samples named the check for a single colour.

## Consequences

- **Timed once before and once after**, with the package published as `86d4c0fb` and with the same package holding this
  branch's files, on a copy of the public build. The same imported character (66 materials, 15 textures above 512 pixels,
  which the old check read 1.75 GB from) appeared for the first time in the session. Two other games ran and the
  processor was at 76 to 100 %, so these are no times of a quiet computer:

  | Milliseconds of the clock | Before | After |
  |---|---|---|
  | longest frames, first of its model | 1,566, 1,215, 260, 248 | 1,463, 132, 128, 100 |
  | all frames over twice the median and 8 ms, together over the median | 5,985 | 2,979 |
  | longest frame, second of its model | 192 | 162 |

- **One stop of about a second and a half is left** at the first appearance, about when the NPC is made. It was there before
  and has not been looked into. By their size the character's 420 MB of large textures, all loaded in one frame, are the
  first suspect; loading them one a frame before the NPC is made would show it.
- Counted again with the changes, in another scene with the two characters of the first table: the 1,900 calls for an entity's class
  are gone from the 149 busiest lines, and of the 600 for the bones' speed a few dozen are left. Of the characters'
  textures the check for a single colour read 3 MB each.
- Still done in the game's thread: the engine reads and uploads each of a character's textures, 10 to 50 ms each on the
  busy computer, and the physics of its first instance is built.
- Changed natives: `gmcl_mmdhl_win64.dll`, `gmsv_mmdhl_win64.dll`, `mmdhl_runtime_win64.dll` and `mmdhl_worker.exe`
  (`source/first-appearance.patch`). The Lua asks nothing of the natives that the released ones do not have.
