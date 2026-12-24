# 0517. A character is loaded once, made in parts, and nothing waits for the renderer in the middle of a frame

- **Status** Accepted 2026-12-23, in the performance round "turbo".
- **Scope** The Model Hotloader's Lua and natives, the RTX fixes' Lua (the BlueFlyTrap fix and the material pipeline), the
  Advanced Material Editor, the companion's steady eye whites. Package only.
- **Extends** [0458](0458-what-is-done-in-the-frame-a-character-appears.md),
  [0460](0460-a-characters-pictures-come-before-it.md) and [0467](0467-character-loading-and-drawing.md); keeps the checks
  of [0234](0234-what-a-server-a-workshop-item-and-lua-may-reach.md) and
  [0454](0454-nothing-of-a-modules-state-held-while-lua-runs.md).

## Context

The game's thread was followed from the click to the standing character (session `load-t1`, a full copy of a large
installation, on a computer that had other work). What stopped it:

- **Both ends of a hosted game loaded the same character at the same moment**, each for itself: read, checked and kept
  twice. One load worked through its steps one after the other, and decoded the pictures with transparency a second time
  to look at their pixels.
- **The two loads wrote and read the same small files.** One could not open a file while the other replaced it, and the
  spawn ended with "Cannot read ...\names\assets\<id>.json" and no character. The released package has this race too;
  loading faster made it nearly certain.
- **The server made the character in one tick**, 116 ms the first time and 55 ms after that.
- **An antivirus looks at a file when it is opened for the first time**, 4 to 14 ms each. `file.Exists` and `file.Size`
  open the file too. A spawn asked them five or six times on the game's thread, and the scan of the Workshop characters
  after a map's start thousands of times: a median of 6.3 ms in each of 515 frames.
- **Whatever makes or looks up a material, a texture or a model waits until the render thread has finished its whole
  job**, 15 to 20 ms, however little the call itself does. Three places did it in the middle of a frame for every entity
  that appears, props too.
- **The first character of a map brought what all later ones share**: the box that stands for a character on the client
  (48 to 74 ms), the game's own animations on the server (32 to 57 ms), the stock models a carrier's proportions come
  from.

## Decision

1. **A hosted game loads a character once** (`sharedAsset`). The client's and the server's module meet in the library they
   share: whoever comes second waits for the first, or takes the model it still holds. Each end keeps and drops it by
   itself, and when the end that loads closes, the waiting one begins anew. A dedicated server is as before.
2. **The steps of a load run side by side.** Up to three threads of low priority check the textures while the model is
   read. The transparency is read from the materials archive, which holds the same pixels uncompressed; without that
   archive, or with one of another size, the picture is decoded as before. A loaded character lets go of the file reader's
   copy of its geometry.
3. **A carrier is one object for both ends**, looked up by its key instead of going through 100 KB of JSON for every
   presentation, and a repeated spawn uses the manifest that Lua still holds (`mmdhl.DecodeRig`). What Lua reads is
   decoded by the game, as before. The natives have a decoder of their own that takes half the time and is not used: it
   reads the last bits of a number more exactly than the game does, and a carrier's scale and mass go into the options a
   fit is known by, so one carrier could have become two.
4. **A file of the cache whose name fixes its content is written once and never replaced.** Reading one waits up to a
   quarter of a second for a file that is just being replaced or deleted, and shares its deletion. A file that stays
   denied is waited for once in ten seconds, not each: a deletion reads the manifest of every character.
5. **The server makes a character in three parts:** the carrier's manifest, its files, then the entity. Quick parts follow
   each other; once 2 ms of a frame have gone by, the next frame goes on. Everything about a spawn is in one table that is
   emptied at its end, because LuaJIT keeps the first closures whose calls it has compiled, with all they reach. The
   client's hair and clothing come a frame after the entity; a corpse, a player and a ragdoll that takes the place of
   another get theirs at once.
6. **Whether a file is there, how large it is and when it was written is asked without opening it** (`mmdhl.InCache`,
   `mmdhl.CacheFile`), also by the Workshop scan. What a spawn has to open is opened first by a thread that works for it.
   Whether an archive is still mounted is looked up once a frame; only what was seen is kept, and only until the frame
   ends.
7. **Work that needs materials and can wait runs at the end of a frame**, where the game waits for the render thread
   anyway, and gets a bounded share of it: a character's pictures and its materials, the copies of the eye whites, the RTX
   fixes' look at a new entity (1 ms a frame). What has to happen before an entity's first draw does not ask the entity:
   the BlueFlyTrap fix takes the names from the model's file. The Advanced Material Editor asks nothing when no rule,
   preview or leftover concerns the entity.
8. **What only the first character of a map needs comes while the map loads**, if there are characters on this computer.
9. **The Workshop scan takes its 4 ms once a frame**, also on a server that is behind and runs up to 48 ticks in one.
10. **The rows of the library window come in parts:** what can be seen at once, the rest in the frames after it.

**Built, and switched off: a character's pictures in strips.** One 4096 x 4096 picture still holds the game up for 90 to
120 ms, because the game reads it, changes the order of its bytes and copies it in one go. The natives can make the
textures themselves and give them to the game in strips of a few milliseconds a frame (`picture_textures.cpp`,
`pictures.cpp`). In the first session in which they ran (`load-feed3`) they gave each picture up at its first strip, and
the game loaded it 60 to 420 ms later than without them: the game works a texture's size out at its first write, and the
check before it took 0 x 0 for another size. Corrected, every texture they gave was right (`load-feed4`, 223 of 20
characters): 217 are the game's in every level, and the other six, one 512 x 256 picture that six characters share, are
exactly the file, where the game leaves varying remains in the byte that an opaque picture does not use. 28 pictures of
other sizes, such as 300 x 300, stay with the game. The two commands that load all textures again left theirs alone. They
took 97 to 247 ms of the game's thread for a character, with a longest frame of 14 to 51 ms, where the game itself takes
494 to 765 with one of 89 to 112.

They stay off all the same: the two commits that correct them and switch them on are on a branch of their own,
`claude/turbo-w-load-strips`, nobody has reviewed these, and no session has spawned a character with them. Until then the
natives do not offer the two functions, and the Lua takes its other path: a thread reads the archive, the game loads the
pictures, one large one a frame, as since 0460.

## Consequences

- **The same model:** every field a load fills is identical for 535 of 535 characters, against the released natives and
  against the state before (compared outside the game).
- **Loading for both ends of a hosted game**, outside the game on a busy computer, medians of three. The memory is what
  the process holds more afterwards; the release of the parser's objects
  ([0519](0519-a-characters-vertices-are-made-where-they-are-drawn.md)) has its share in it.

  | Character | Released | With this record |
  |---|---|---|
  | 131,000 vertices, 780 MB of pictures | 4,824 ms, 238 MB | 1,052 ms, 57 MB |
  | a second one | 2,008 ms, 179 MB | 694 ms, 48 MB |
  | a third one | 1,919 ms, 212 MB | 737 ms, 50 MB |

- **A character that comes back** stands there 0.04 to 0.05 s after the click, and the longest frame of ten returns took
  16.5 to 19.4 ms (`load-end2`, 1920x1080, other programs at 91 % of the processor). Ten spawns and removals left nothing
  behind: the process held 8,904 MB before and 8,920 after.
- **Single calls on the game's thread** (sessions on a busy computer, the last one, `load-t4`, at half the speed of the
  others): the server's 116 ms for a new character are three parts of 11.7, 12.6 and 25.2 ms in frames of their own, the
  game's own animations 3.8 instead of 32 to 57, the box that stands for a character 2.7 instead of 48 to 74, the
  BlueFlyTrap fix's look at a new entity 1.2 instead of 16.5. What the first character needed adds 84 ms to a map's load
  on the client and 8 on the server.
- **Interrupted spawns** end in order: the game closed, the map cleaned or changed 0.35 s into a load, a second click
  while the first character loads (`load-end2`, `load-cut1`, `load-cut3`).
- **The race:** two threads loading one small character failed in 3 of 450 loads with the released natives and in 0 of 450
  with these. `shared_cache_tests` fails with the old ones and passes with the new ones.
- 42,036 spawns with random refusals, errors, leaving players and cleaned maps each ended exactly once.
- A fault in one load is now met by both ends. Older natives with the new Lua, and the other way round, work: each new
  function is asked for before it is used.
- What still stops the game at a first spawn is the game's own loading of each large picture. The times of whole spawns
  are in the [round's report](../handover/turbo-report.md).

## Alternatives considered

- **Compressing the pictures:** it would change them, and with them the hashes by which the renderer finds PBR, categories
  and eye whites.
- **The scan on a thread of its own:** not needed at the time it takes now.
