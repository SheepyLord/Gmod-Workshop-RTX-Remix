# 0448. Bullet holes from the game's hits

- **Status** Accepted 2026-12-21, merged on 2026-12-22 and shipped off until the user has tried it, on the user's
  "Review and merge all items" of 2026-12-21. How its settings are kept, that nothing runs while it is off, whom it
  spares and what waits for a later frame: [ADR 0453](0453-bullet-holes-before-anyone-turns-them-on.md). Phase 3 of the
  plan for GitHub issue 41 ([issue41-hotloader-damage-plan.md](../handover/issue41-hotloader-damage-plan.md)), started
  on the user's "Start phase 3" of 2026-12-21 after phase 2
  ([ADR 0444](0444-bullet-holes-painted-by-the-hotloaders-natives.md)). The user's decisions of 2026-12-20 hold: Model
  Hotloader characters only, holes that keep the PBR, clothing and accessories tear by default, off and not announced
  until the user has tried it.
- **Number** First committed as 0445 (8cf4667b); renumbered 0448 on 2026-12-21, as `main`'s 0445 is the old API
  clients' material fix and other branches hold 0446, 0447 and 0449.
- **Scope** The Model Hotloader's Lua (`mmdhl/damage.lua` in both realms, `mmdhl/damage_ui.lua`, `ui.lua`, the autorun,
  the seven catalogs), four more of its native bindings and the Procedural Bodygroup Destruction add-on's target check.
  No runtime or loader change, no changelog line.
- **Report** [issue41-phase3-report.md](../handover/issue41-phase3-report.md).

## Context

- The server sees bullets and damage; each client draws its own picture of a character, whose pose (ragdoll
  interpolation, physics of hair and clothing) differs a little from the server's and from other clients'.
- Source applies a shot's damage to an entity once for all its pellets (multi-damage), at the position of the last one;
  `PostEntityFireBullets` runs for every traced bullet, with its trace.
- The game's bullet damage add-on in the package (Procedural Bodygroup Destruction) also takes every bullet hit on a
  ragdoll, NPC or player and, on a Hotloader carrier, fails on a model without a mesh.

## Decision

1. **The server sends hits, each client paints them.** A traced bullet on a carrier that takes holes
   (`PostEntityFireBullets`, every pellet on its own) goes to the players who see its point (`net.SendPVS`) as the
   entity, the bone it hit (a ragdoll's physics bone, an animated model's hitbox, else the nearest bone), the point and
   the direction in that bone's frame, the damage, the kind and a serial that seeds the hole's edge alike on every
   client. Bullet damage that came without a traced bullet goes a tick later unless a traced bullet hit the entity in
   that tick; an explosion sends a few holes toward random bones from the blast. At most 30 hits a second per entity,
   30 at once.
2. **The client finds the hit on its own pose**: the point and direction back from the bone, the shot traced 12 units
   before a bullet's point (40 before a blast's bone) through the drawn mesh, a hole of 0.5 x sqrt(damage / 5) units
   times the player's size setting.
3. **Settings, as the plan names them.** The server's (archived, replicated; only the host changes them): the switch
   `mmdhl_damage` (0) and who takes holes (ragdolls, NPCs, players, corpses) and explosions (all 1). Each player's own:
   show holes, size, ragged edge, cut through inner layers (on), parts that tear (clothing and accessories, every part,
   or each character's own choice kept per asset on that computer), holes per character (64), hole texture (512). A
   Bullet holes sub-tab of Physics & Performance and a Utilities section; the texts in the seven catalogs.
4. **Only a hit that painted texels is a hole**: a hit on skin, or on cloth no setting lets tear, is not kept, so it
   neither counts against the holes per character nor offers a clear. **Past the holes per character, the newest three
   quarters stay**, painted again into new masks at once (one call), the old masks destroyed half a second later, after
   any draw queued with them.
5. **Clearing**: the right-click entry clears one character for everyone who sees it (`CanProperty`); a button and
   `mmdhl_damage_clear` clear every character on this computer.
6. **The chunk index is built on a worker thread** when a character appears with the switch on, so its first hit does
   not wait for it.
7. **The standalone add-on leaves Hotloader carriers alone** (`BBS.GetDamageTargetKind` returns nothing for them, on the
   server and on clients).
8. **Not yet**: players who join later see no earlier holes, a client-side corpse does not take hits, and duplicates and
   saves keep none (phase 4).

## Alternatives

- **The server painting and sending pixels**: masks are per client and per part; sending texels would cost far more
  than a hit, and the server has no RTX Remix.
- **World coordinates in the message**: the client draws the character up to a tenth of a second later and in its own
  pose, so a world point lands beside the cloth it hit.
- **Dropping only the oldest hole past the limit**: each hit past it would paint every kept hole again; three quarters
  kept makes that a quarter as often.
- **One hit per shot from `EntityTakeDamage`**: a shotgun's pellets would make one hole at the last pellet's point.

## Consequences

- Hits cost the network a message of under 20 bytes each, only to players who see them.
- Each client's holes follow its own pose; a character's holes differ slightly between players.
- A character's first holes on a computer cost its masks' creation (4.4 ms for the first hit in the PoC, then 0.7-1.8 ms
  a hit); the limit's repaint costs one longer frame. Six damaged parts left the frame time as it was (6.19 against
  6.20 ms).
