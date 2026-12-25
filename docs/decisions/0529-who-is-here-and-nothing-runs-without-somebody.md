# 0529. Who is here, and nothing runs without somebody

- **Status** Accepted 2026-12-24, in the round "alive".
- **Scope** The Model Hotloader's `mmdhl/carrier.lua`, `instances.lua`, `anatomy.lua` and `damage.lua`, their tests.
  Package only. Extends [0273](0273-the-hotloaders-frames-cost-nothing-without-a-character.md) and
  [0520](0520-the-packages-lua-works-when-something-changed.md).

## Context

- A Hotloader character takes nine forms: an NPC, a player, a ragdoll, the body that stands in for an NPC the active
  ragdoll has taken, a corpse of the server's or of one game alone, the model that dances in a player's place, another
  add-on's copy of a player, an editor's preview, any other entity that wears one. Each part of the add-on told them
  apart in its own way. The networked `MMDHLRole` looks like the answer and is not: `persistence.lua` binds every new
  entity again a tick later and writes `ragdoll` over a corpse's role.
- Nothing said that a character came, became something else or went. So everything that gives characters something
  looked for them: the joints every second and at every new ragdoll of the map, the holes twice a second, the active
  hands four times a second. A character is also handed from entity to entity with its native instance (hair,
  clothing, holes): an NPC to its body, to its corpse and back; who looked twice a second saw it late or not at all.
- With the joints and the holes on by default
  ([0530](0530-the-ragdoll-joints-and-the-bullet-holes-are-on-by-default.md)) their tick, their timers and their look
  at the fingers would run in every game, with a character or without one.
- The round's life layer needs the same answers at once, not twice a second.

## Decision

1. **`mmdhl.CharacterKind(ent)`** says in either realm what a character is now, whom it stands in for, and whether
   anything of it is shown (`npc`, `player`, `ragdoll`, `body`, `corpse`, `dancer`, `copy`, `preview`, `prop`; `of`;
   `hidden`). It asks the class and the values that name a former actor, never the role. A dead player is hidden (the
   corpse is shown); a body that has given its NPC back waits hidden and is never a corpse.
2. **Three hooks**, `MMDHLCharacterAppeared(ent, who)`, `MMDHLCharacterChanged(ent, who, was)`,
   `MMDHLCharacterGone(ent, who)`, and `mmdhl.Characters()` for whoever is switched on later.
3. **Noted, then looked at.** The networked values that tell who somebody is, an attachment, a removal and the
   client's instances note an entity; it is looked at once, when all of a spawn, a death or a takeover is done: on the
   server from a zero timer, on a client at the end of `mmdhl.UpdateClientInstances`, before the frame's poses are
   taken. No hook and no timer of its own waits for anything. The server's list still finds what no value told of.
4. **Whoever takes over comes before the one who goes**, so that what is kept of the one can go to the other, and
   nobody is told of a change of somebody whose coming they have not heard of. **Each listener is called by itself**:
   `hook.Run` ends at the first that fails, so the hook table is walked here, and one that fails is named and costs
   nobody else their event. **What is being removed is told of once.** It stays valid until the server's tick ends,
   and the motion player sets a value on the model that danced after removing it; looked at again, it would have come
   back for good. A removal is told of inside whatever removed the entity, so a listener may be running inside any
   hook: **it adds hooks from a zero timer**, since the game walks an event's table while it calls it.
5. **On a client a character is here while its native instance is**, since nothing can be done with it before; `from`
   names whose instance it took over: when it was handed on twice in a frame (a body to its NPC, that one to a corpse)
   the one who was known to have it, and nobody when it is a new one.
6. **The joints and the holes run while there is somebody to run them for.** The joints' tick while a ragdoll is
   moved, their sweep of each second while a Hotloader ragdoll, corpse or body is here, the fingers' `Think` while one
   is on the screen, the holes' look twice a second while a character is. A new ragdoll is taken when it is told of;
   one the active ragdoll's engine lets go of at once instead of within a second.
7. **A ragdoll at rest asks for little.** The relaxed fingers, on for every player with the joints, read 6 bone
   matrices and 30 finger bones of each ragdoll within 1,500 units in every frame, for as long as it lay there: a
   server's update, which puts fingers back, is to be mended at once
   ([0437](0437-relaxed-fingers-survive-server-side-bone-changes.md)). It puts every bone back at once, so the one
   bone that was turned furthest tells of it, and a resting hand needs its own matrix only. Every bone is read each
   0.1 to 0.19 s, for another tool that has turned one: what the tool turned shows from its first frame on, the rest
   of the hand follows then. (0437 says that the update is never seen. Its first one for a ragdoll is, for one frame:
   it comes between `Think` and the picture, 12 of 12 times, with every bone read as before 6 of 6 and with one bone
   read 6 of 6. A look right before the poses are taken, in `mmdhl.UpdateClientInstances`, would end that.)
8. **A bone follower is nobody.** The engine gives a `prop_dynamic` that wears a character 18 hidden physics entities
   with its model's name; they were bound and listed as characters.

## Consequences

- Seen in the game, both realms, every form (2026-12-24): an NPC, a ragdoll, both kinds of corpse, hidden by the
  server, not sent for a second, pasted, removed, a player model, a death, the next life, a dance, another model, a
  body of the active ragdoll taken, given back and dying, the map cleaned. Each told once, in the order of point 4.
- **It showed a fault of the published package: a dead player was drawn twice.** On a client `Player:Alive()` goes on
  saying yes for 40 to 90 ms after a death; the corpse is there at once, was refused the player's native instance
  (`mmdhl.TransferPresentation` never takes a living player's) and made its own, so the character stood beside their
  own corpse until the next life. The health is gone at once: `mmdhl.PlayerLives(ply)` asks for both. The corpse has
  the player's hair, clothing and holes now, as an NPC's corpse has.
- What runs, read from the game's own hook and timer tables: in an empty map no tick, no timer and no `Think` of the
  joints or the holes; beside an NPC the holes' look twice a second; beside a ragdoll the joints' tick and sweep on
  the server, the relaxed fingers and the sweep on the client; after the last one has gone nothing again. The holes'
  seven event hooks on the server stay: they cost when somebody is shot, hurt, dies or spawns.
- What a value tells can reach a client some frames after the entity: a dancer is a `prop` for a frame or two, then
  changes.
- An entity the server hides is no longer sent, so on a client it counts as out of sight: its world stays for up to a
  minute.
- Tests: `test_hotloader_idle_frames.py` (the server's half: `server_who`, `server_who_handover`,
  `server_who_listeners`, `server_who_removed`, `server_who_unannounced`), `test_hotloader_absence.py` (the client's
  half: every event has to fit the worlds that are made and destroyed), `test_hotloader_anatomy.py` (`nobody_here`),
  `test_hotloader_damage.py` (`off`). 87 wrong lines put into the four files one at a time: all caught.

## Alternatives

- **The nine tests in each feature, as before**: three polls today, more with the life layer, and each a little
  different.
- **Hooks in `AttachNative` and `inherit` themselves**: they run in the middle of a spawn, before role, options, parts
  and the former actor are set, and miss what other add-ons bind.
- **A look at resting fingers in every fourth frame** (the review's proposal): as cheap, but up to three frames of
  flat fingers after a server's update, which ADR 0437 rules out.
- **A second kind for what is hidden**: a listener has to know that a hidden NPC is an NPC (its holes go to its body).
