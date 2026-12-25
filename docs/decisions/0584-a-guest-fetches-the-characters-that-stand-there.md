# 0584. A guest of a server fetches the characters that stand there

- **Status** Accepted 2026-12-24, in the round "alive" (round three; found by playing with a second player).
- **Scope** The Model Hotloader's Lua: `sharing.lua`, `actors.lua`, `instances.lua`, `seen.lua`, `scene_sharing.lua`;
  the first file of the glass, the sounds and RTX Water. Package only, no change to the natives. Replaces, for players
  on another player's server or on a dedicated one, what [0099](0099-saved-characters-load-on-first-use.md) and
  [0326](0326-a-game-a-player-hosts-makes-no-saved-character-ready-ahead.md) left as it was: "a player on another
  server mounts the carrier now".

## Context

Measured in a real game with two players on one computer (host and guest both with the package, 40 ms between them),
and on the files of the 19 characters published in the test copy:

- On joining, the server names every NPC and player model it has saved. The guest's computer asked for each one at
  once and fetched them one after the other, seen or not: 0.3 to 0.4 MiB a second without a pause, with a panel on the
  screen all the time. A character is 37 MB over the net (mean; 85 at most) and some 380 MB on the guest's disk,
  because the game's textures are made there. A host with a hundred characters sent 4 GB for hours, and the guest's
  disk filled by 38 GB.
- Whoever was spawned in the meantime came to the end of that line: with 19 characters 30 seconds, during which a red
  ERROR sign stood there.
- For each request the server read and hashed every file of the character on the game's own thread, the archive of its
  materials (150 to 850 MB) as well: 0.27 to 1.7 s in which the host's game stood still, for every character and every
  guest. The guest's game did the same once it had made the archive.
- After a refusal (a full disk, a withdrawn model) the character that stood there asked again thirty times a second,
  and Cancel on the panel lasted a twentieth of a second.
- A new NPC waits until all who could see it have drawn it, four seconds at most (ADR 0562). A guest without the Model
  Hotloader can never say so, nor can one whose files are still coming: near them every character stood still for the
  whole four seconds, for everybody.
- On a server with `sv_allowcslua 0`, the game's default, a guest's game ran the glass, the sounds and RTX Water twice
  when the host has the package too: the copy the server sent, and this computer's own, which the RTX client module
  starts afterwards and which sends and hears no net message (ADR 0347, ADR 0348). Both keep their parts in one global
  table, and the second took it over: panes stood and got their cracks, but nothing of them ever fell, no dice, no
  pieces, and five kinds of sounds were missing. (With `sv_allowcslua 1` there is one copy, and all is right.) The RTX
  fixes had been left out of the second start for the same reason.

## Decision

1. **Told is not fetched.** The registration carries a brief of the character (some 300 bytes: name, role, model,
   version). A guest who has not the files lists it by name in the NPC tab and the player-model selector and asks for
   nothing. The brief is checked like everything another computer sends: it has to be a carrier's own brief of a
   version this module loads. The list goes out in portions of some 8 kB, ten a second: the engine drops a player for
   whom 256 kB of reliable messages wait, and 900 carriers with their names are 320 kB. The host's own client, which
   reads the files, gets no briefs and the whole list at once, as before. A model that is approved while others play
   is told by its name alone, no longer with the whole list again.
2. **Fetched is who stands there**, the nearest first and looked at again before each one; whom the player asks for
   goes before them (whoever a menu shows, of several in a row the last; their own player model and its hands).
   Whoever has been out of sight for ten seconds is taken out of the line and asks again when they are back. What is
   under way is not interrupted.
3. **No ERROR sign.** Until the files are here the entity is not drawn. Its name stands there, with a bar while it is
   fetched, "waiting", or the reason why not; up to 2,500 units and where nothing is in between. A hint says once what
   these names are. The panel is there only while something is fetched.
4. **The archive is not hashed.** The manifest names its size only. A guest makes it from the same pictures with the
   same recipe (`materials-v5`), uncompressed, so its size follows from them; a guest who cannot make it, or whose
   archive has another size, gets the server's, and then the server reads it, once for as long as the file is the same
   and one in half a minute for each player, and sends its hash with it. A manifest is kept for as long as its files
   keep their size and time, not for a minute. What a guest has already is hashed for four milliseconds of a frame at
   a time.
5. **A refusal is heeded.** Asked for again after 5, 15, 45 seconds and so on up to five minutes; after Cancel only
   when the player asks for the character, as by looking at it in a menu. A withdrawn character is taken out of the
   line, and a transfer of it ends.
6. **Waited for is only who can answer.** The server asks players who have the Model Hotloader's client side, and one
   whose files are still coming answers at once.
7. **One copy, the server's.** The three add-ons' own first file ends when the RTX client module starts it and the
   server's copy is there already, also when this computer's package is the newer one: the server's glass and
   characters speak the server's messages, its characters and sounds ask its water, and the one copy that hears them
   is the server's. It runs on this computer's native modules, as the Hotloader's Lua always has; the modules of this
   version still have every function that the published version's Lua names (water 16, glass 31, Hotloader 183).
8. **The scene rests.** The objects that hair and clothing touch were told to every player twenty times a second, 70
   to 250 kB a second each, moving or not. A snapshot in which no object has moved is told again once a second only;
   the first step after a rest takes a twentieth of a second as every other.

In a single-player game and for the host of a game nothing changes, but that their game no longer stands still for a
guest.

## Consequences

- Joining costs nothing but the briefs: 30 kB for a hundred characters, told within half a second; for 900 it takes
  six seconds until a guest's menus have all of them. What a host sends is what the guests meet.
- A guest who meets somebody new waits for that one: a minute or two at the net's speed for 37 MB. That was so before
  for whoever came last.
- The free-space rule is as before and lies in the natives: a file is refused when less than 512 MiB would be left.
  Its refusal is now shown at the character and not repeated all the time. What a guest has fetched stays on the disk.
- A material archive that is damaged on a guest's disk and keeps its size is not noticed any more; its hash used to
  tell. A wrong one of the right size cannot come about otherwise: it is written in one go, and its name covers the
  pictures it is made of.
- A slow computer may take its time over an archive: up to ten minutes, and the server waits as long while no file is
  asked for. After one minute both had given up, and a second archive was begun beside the first.
- The first request for a character still hashes its pictures and its model on the server's thread, 40 to 140 ms, once
  in a session. Two functions that would do it beside the game are written down for the next natives
  (`RequestSharedManifest`, `RequestSharedFileMatches`); the native module was not opened for it on the evening before
  a delivery.
- The Advanced Material Editor, the bodygroup tools, the bullet-break simulator and the companion still start twice on
  such a server, as before; nothing wrong was seen of it. The place to end it for all is the client module's
  `bootstrap.lua`, with the next native build.
- All of this was measured with the loader's server view (ADR 0363, ADR 0364) standing aside, as it does for every guest of a host who started
  with RTX: such a host sends its own guard view of `includes/init.lua` (`loader/guard/early.cpp`), which is not among the files the view knows.
  On a server that has the whole package and sends the game's plain file, the view starts; `NativeLoaderRTXStart()` answers false behind it, and
  the Hotloader, the glass and the sounds that the server sends stop at their first line (read, not played). Whoever teaches the view the guard's
  file has to let the package's own server Lua through first, or guests of every RTX host lose the characters, the glass and the sounds.
- Both sides of a game run the server's Lua files, so the new manifest never meets the old reader. A guest with older
  natives makes the same archive: its name carries the recipe's number.
