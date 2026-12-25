# hotloader_damage_harness.lua

Runs the Model Hotloader's bullet holes Lua (`packages/model-hotloader/mmd_hotloader/lua/mmdhl/damage.lua`, GitHub issue 41)
under LuaJIT with the game's API stubbed: vectors, yaw-only angles with `WorldToLocal` and `LocalToWorld`, console
variables, hooks, timers, net messages, properties and entities whose bones lie along +X, each turned by its index times
90 degrees.

```
luajit hotloader_damage_harness.lua <scenario> <lua/mmdhl folder>
```

Scenarios:

- `offon`: with characters here that have holes on the server, off asks for nothing and leaves nothing running; on again asks
  for each one's log once more.
- `respawn`: a player with holes dies and lives again at once: the corpse has their native instance and keeps the holes.
- `settings`: the switch is 1 and the server watches the game from the start (ADR 0530), who takes holes and explosions on,
  the players' own defaults, no console variable archived; nothing written at a start; what somebody changes, an "off" too,
  kept in its realm's file, there at the next start, gone when it is back at its default; a kept file's values checked; a
  file from before with the switch at 1; the two right-click entries. The other scenarios begin with the switch turned off.
- `off`: while the switch is 0 no hook, timer, message, bone read or networked flag on the server, whatever happens to a
  character and whatever clients ask a thousand times, but the answer to a guest's own **Clear all holes**, to that guest
  alone and five times; the client's one-off read of the switch and nothing after it; the client's look every half second
  only while a character is here (ADR 0529), and nothing it knew of one that is gone; every
  hook there when it is on, and the clients told, once; nothing left on either side when it is off again; the logs kept but
  the players'; a client that joins with the switch on reads it.
- `server`: which entities take holes and with which settings, each kind alone off, a kept corpse told from a ragdoll; a
  traced bullet's message (the bone, the point and the direction in its frame, the damage from the ammo, the kind, a
  serial) to the players who see the point and to those who have the character in sight, also through a camera, who are
  looked for once a tick, and the point back in the world; nothing for other entities; the rate limit (30 at once, 30 a
  second); bullet damage without a traced bullet sent a tick later, and not again when a traced bullet hit in that tick,
  before it or after; an explosion's hole, none with explosions off; players in god mode and those the gamemode protects
  spared on a server, not alone in a game; a character a body stands in for takes no hit of its own, and what had it taken is
  the body's; the clear message to everyone; the right-click entry's filter, its reach for a ragdoll and for a player, its
  pace, nothing without hits; the clear of all holes, for everyone from the host and for one screen from a guest; 65,600
  hits whose serials go on and whose seeds fit their 16 bits.
- `client`: what lies beneath a hole told to the natives when the switch turns on and at each change, not before; a hit's shot
  on the hit bone of this pose, the hit on its bone for the natives, and its options, a hole's size with its end, the cut's
  depth and a shot traced as far as it may go; the player's settings and a character's own parts in the options; past the limit the newest three quarters
  painted again in order; a hit that painted nothing neither kept nor counted, and no clear offered for it; a hit on a
  loading character left to its log, which is asked for once it loads; a chunk index asked for once an instance, and nothing
  kept of an instance that is gone; the server's clear, a clear of everything, which asks the server, and the right-click
  entry's, which clears a corpse only this game has here; nothing without RTX Remix's masks; a server message painted; a hit
  whose mask the runtime refused not taken for had.
- `resolution`: how fine holes are when the player leaves it to the package: by the graphics preset in Remix's own files (read
  again only when they changed, looked at twenty seconds apart), chosen on the RTX Remix tab or replayed from there, else by the
  loader's performance tier; the player's own choice over all of it.
- `log` (phase 4): the server keeps each entity's last 64 hits in order, with the seed and the serial the message
  carries; a player who asks gets the log alone, all of it or what came since the serial they have it up to, nothing when
  nothing did, for an entity without hits or with the switch off; many logs go out a window of bytes at a time, more as each
  arrives, for each player apart, none twice nor for an entity gone or cleared by its turn, at most 64 taken at once and 20 a
  second per player; a log goes with the character that took it, and stays with an entity that carries none; a
  corpse and a player's ragdoll take the log with its serials beside what they took themselves, a stand-in body and the
  character it gives back share theirs, in order and the newest 64; a player's next life starts without holes and the
  games that see it are told;
  a copy stores the hits as numbers, a paste keeps the holes and seeds with new serials and stores them again when
  copied, once, also an NPC that got the copied one's fields; a dupe's bad hits, other versions and assets are refused, 100
  hits keep the last 64; the clear empties the log
  and the next copy. The pose of a hit: its numbers; one reading a tick, one pose for a body that only sways, another for
  one that moved; bones the server has not set up left out; the poses arriving with their hits, each once, one for each of
  64 hits on a body that never rests, the newest when there is less room; in a copy, a paste and a corpse; eight kinds of bad
  pose refused while the hit is kept; a version 1 copy read. The
  word on a hole: taken once, from the host's game alone, for a hit some log holds (a corpse has it too), only in range
  and only with the shot and its cut before the bones; a shot that cut nothing is not one nobody spoke of, on the wire and
  in a copy; the words before the poses, no pose beside a word that says all; the longest log there can be within a
  message; 126 rows arrive, 127 are refused; numbers of every sign through their bytes.
- `replay` (phase 4): a new instance's log asked for once, again when the character comes back into sight or gets a new
  instance, never for a client-only entity; what this game has of it painted again at once and only the rest asked for;
  another log in its place, another character's none; the server told that a log came; a log paints only the hits the
  instance lacks, oldest first, two a frame at the stubbed clock; a hit painted live is not painted again from a waiting
  log; nine live hits at once: three in the frame, the others in the next ones, the characters in turn, before any of a log,
  one on a character that died meanwhile on its corpse, none on a cleared or a loading one; a thousand hits on ten
  characters: no more wait than each may have holes, the newest, and those of characters that are gone go with one look; the
  live and log messages read, a log's hit given to the natives with its pose's matrices, its place on the bone and its word,
  the word without a pose too, the pose's text made once; what this game saw of a hole kept
  for its own repaints, before the log's word, and told to the server by the host's game alone, never from a repaint nor
  when it is empty; a log
  longer than the holes per character paints its newest; a clear drops queued hits; a hit on an NPC that gave its
  instance to its corpse lands on the corpse (client-side or the server's); the holes follow the instance to the corpse
  and go when nothing draws it; Show holes off clears every character and on brings every log back; Clear all holes for good,
  also on a character not seen since.

Every number written to a message is checked against its bits, and read with the bits it was written with.

Prints `PASS <scenario>` and exits 0, or raises with `FAIL <scenario>: <why>`. Reads the Lua file only; no side effects.
Run by [`test_hotloader_damage.py`](test_hotloader_damage.py.md).
