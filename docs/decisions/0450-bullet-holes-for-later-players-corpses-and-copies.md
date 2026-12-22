# 0450. Bullet holes for players who see a character later, corpses, duplicates and saves

- **Status** Accepted 2026-12-21, merged on 2026-12-22 and shipped off until the user has tried it, on the user's
  "Review and merge all items" of 2026-12-21. How a log goes to a player and what a clear of all holes does:
  [ADR 0453](0453-bullet-holes-before-anyone-turns-them-on.md). Phase 4 of the plan for GitHub issue 41
  ([issue41-hotloader-damage-plan.md](../handover/issue41-hotloader-damage-plan.md)), started on the user's "Yes, start
  phase 4" of 2026-12-21 after phase 3 ([ADR 0448](0448-bullet-holes-from-the-games-hits.md)). The user's decisions of
  2026-12-20 hold: Model Hotloader characters only, off and not announced until the user has tried it.
- **Scope** The Model Hotloader's `mmdhl/damage.lua` (both realms). No native, runtime or loader change, no changelog
  line.
- **Report** [issue41-phase4-report.md](../handover/issue41-phase4-report.md).

## Context

- Each game paints the hits the server sends it (phase 3). A game misses the hits made before its player joined, and
  those made while a character was out of its sight: a hit goes to the players who see its point, and the Hotloader
  releases a dormant entity's instance (`instances.lua`), so a character that comes back into sight has a new instance
  with no holes.
- An NPC's or a player's instance passes to its corpse on the games that saw the death (`TransferPresentation`); a
  corpse the server keeps (`ai_serverragdolls 1`) is a new entity.
- The duplicator copies an entity's Lua fields into its copies by reference and keeps entity modifiers, which a paste
  and a loaded save (`gmsave`) apply; the Hotloader stores its own state at copy time by chaining `PreEntityCopy`.
- Phase 3's hit serial was also the seed of the hole's edge, and the server counted from 1 in each game.
- Phase 3's **Show holes on this computer** stopped painting new holes but left those already painted, though its
  tooltip says "Turn this off to see every character whole, whatever the server does".

## Decision

1. **The server keeps each entity's last 64 hits** (its log), in a table of its own rather than a field of the entity,
   and drops it when the entity carries another character.
2. **A game asks for a character's log when it gets a new instance for it**: a player who joined, a character back in
   sight, a pasted copy, a loaded save, a kept corpse whose instance this game did not get. At most 8 requests every
   half second; the server answers at most 20 a second and 64 at once per player, and only with a log that holds hits.
3. **Each hit carries the server's serial beside its seed** (2 more bytes a hit). Each instance remembers the serials of
   its newest 128 hits, so a log adds only the hits it lacks, and a hit that comes live while its log entry waits is
   painted once.
4. **A log is painted a few hits a frame**, oldest first, at most 2 ms of a frame, the newest up to the player's holes
   per character.
5. **Corpses**: a corpse the server keeps (`CreateEntityRagdoll`) and a player's ragdoll (`PostPlayerDeath`) take the
   log with its serials; a player's next life starts without holes (`PlayerSpawn` clears them for everyone). On a game
   that saw the death, a hit for an NPC or a player that gave its instance to its corpse (often the shot that killed it)
   lands on the corpse.
6. **Duplicates and saves keep the holes**: `PreEntityCopy` is chained to store the entity modifier `MMDHLDamage` with
   the hits as plain numbers; a paste or a loaded save checks every value, keeps the last 64, and gives the hits new
   serials while keeping their seeds, so the holes look as they did.
7. **Show holes on this computer** off clears every character on that computer; on again asks for every log again.

## Alternatives

- **Sending the logs when a player joins** (`PlayerInitialSpawn`): their game has no instances yet, and a character that
  comes back into sight would still miss its hits.
- **Every hit to every player** instead of to those who see it: a game paints on its own pose of the character, which is
  stale for a dormant one, and a player who joins later would still miss the hits.
- **The log as a field of the entity**: the duplicator's table merge would share one log between an entity and its
  copies.
- **The seed as the serial**: a loaded save's hits would carry the serials a new game counts from again, and a game
  would skip new hits as ones it already has.

## Consequences

- A player who joins sees each character's last 64 hits (or as many as their holes per character).
- A corpse that only exists on a client keeps the holes of the hits that game received; holes off and on again lose them
  (the server has no log for it).
- A request is a few bytes per new instance; a log of 64 hits is about 1.4 KB.
- A replay traces each hit from its bone on the body's pose at that time: on a body that has moved since (a corpse whose
  hits came while it stood), cloth that several bones move can be missed. After a save of such a corpse in the PoC,
  three of six hits made holes again. Holes painted live, and a corpse that gets its NPC's instance, keep exactly the
  holes painted.
