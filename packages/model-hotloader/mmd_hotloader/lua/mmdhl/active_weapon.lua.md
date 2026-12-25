# active_weapon.lua

A character's weapon and what its hands do, for the Dynamic Active Ragdoll
([ADR 0307](../../../../../docs/decisions/0307-active-ragdolls-walls-weapons-hands-and-varied-reactions.md)):
on by default since ADR 0578. The server's alone: [active.lua](active.lua.md) includes it past its client part and
calls it, and nothing here runs by itself (no hook; one timer per weapon dropped). It is never sent to a client.

- **The weapon goes with the body** (`G.Take`, `G.Back`): at a takeover the NPC's active weapon is put on the hand
  of the ragdoll that stands in for it, as the game puts a weapon on its owner (parent, `EF_BONEMERGE`), and is
  seen; the NPC stays its owner. At the hand-back it is the NPC's again. In the second round it was hidden with the
  NPC, and the body staggered empty-handed.
- **Or it is let go** (`G.Event`, `G.Drop`): by [active_model.lua](active_model.lua.md)'s `M.WeaponFate` and the
  setting `mmdhl_active_ragdoll_weapons` (0 always kept, 1 by its size, 2 always dropped): a big weapon at the first
  hit, a small one at the third, at a hit in the arm that holds it (`M.ArmHit`: on that arm's line, not merely
  nearer its joint than any other), at a shock, at a blast or when the body goes down; any at death. The game drops
  it (`NPC:DropWeapon`), which puts it at the hidden NPC's hand; it is moved by
  as much as the body's hand is from the NPC's, not into the ground, turned as its model lies in a hand (`inHand`: the model's own hand bone,
  read once for each model; the game sets it down turned as it likes, and a rifle lay across from one picture to the next), and set moving as the hand
  moved (the module's `Motion`). An NPC with the map's "do not drop weapons" flag (8192) keeps its own, unseen. Add-ons hear
  `MMDHLActiveWeaponDropped(npc, weapon, body)`. Handed back without it, the NPC goes for a weapon that lies within
  400 units (`SCHED_NEW_WEAPON`, 1.2 s after it stands).
- **Who hit it** (`G.Aim`): each tick for a body in the engine's hands: while whoever hit it last (or shot past it)
  is alive, hated by the NPC and the hit is under four seconds old, the engine is told where its hips, spine, chest
  and head are (the module's `Attacker`): the body looks there, and one that kept a gun, whatever gun, points it (told of none, the
  engine holds that hand's palm out against whoever hits it, bent back by 90 degrees, and the rifle in it stands on end; `G.NO_GUN`:
  what is no gun). With `mmdhl_active_ragdoll_aim` at 2 one of those in `G.FIRE` (the pistols, the submachine gun, the pulse rifle, the
  shotgun) fires when the engine says the gun is on its mark (`GunReady`), the forearm is within 12 degrees of the target and the
  hand, along which the gun lies, within 30 (`G.BARREL_COS`): never at the sky. A bullet of the NPC's own,
  with the game's damage for its NPCs, its sound and its flash. 0: it looks at no one.
  The arm of a body the game's physics moves comes to rest beside where the engine points it (13 to 20 degrees over it at 66
  ticks): what it misses by beyond 8 degrees is slowly taken off the places the engine is told (`G.Mend`).
- **Hands** (`G.OwnHands`, `G.BodyHands`): what each hand does is one number on the entity, the networked integer
  `MMDHLActiveHands` (`M.HandCode`): a living NPC that plays its own animation has a grip on what it holds (both
  hands on a big weapon; nothing said of a dancer of the Advanced MMD Animation Player), a body has what its phase
  and the engine's state say, and whether the physics gun carries it (`M.HandStates`; `st.carried`, from the fifth
  round). 0 with `mmdhl_active_ragdoll_fingers` off, and for a body that is the
  game's own ragdoll where the Dynamic Ragdoll Collision Joint is on (its fingers are that feature's). Each client
  moves the fingers: [active_hands.lua](active_hands.lua.md). A body whose hands have a state here is named to the
  package's life layer (`mmdhl.life.Hands(ent, 'active', false, false)`: leave them alone), and given back to it when they
  have none (`st.handsMine`).

Tested outside the game by [`tools/tests/hotloader_active_harness.lua`](../../../../../tools/tests/hotloader_active_harness.lua.md)
(scenarios `weapons`, `hands`).
