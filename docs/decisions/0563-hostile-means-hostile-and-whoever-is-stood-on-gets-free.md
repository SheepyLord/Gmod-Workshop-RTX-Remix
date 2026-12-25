# 0563. Hostile means hostile, and whoever is stood on gets free

- **Status** Accepted 2026-12-24, in the round "alive": the user's "Hostile ragdoll should be more hostile and always
  wants to attack the player" and "ragdoll could try to resist to get off".
- **Scope** The Model Hotloader's `mmdhl/active_will.lua` and `active_burden.lua` (new); the shove a player feels also
  for the plain ragdolls of the life layer. Package only.

## Context

- The game's soldiers forget: hit once and handed back, one stood alert, held its wound, looked at the player and did
  nothing more (attacking or closing in for 32 % of 40 s).
- Whoever lay there let a player stand on it.

## Decision

1. **A character that hates a player has the nearest one as its enemy** from the moment it is there until one of the
   two is dead. It is told where he is, also behind walls, is put into combat, goes for a weapon an NPC can use when
   it has none, and is given something to do when it stands about. Who hurts it from near is dealt with first; what a
   friend of its fires does nothing to it.
2. **Its reactions are shorter**, it is on its feet in 2.4 s instead of 3.8, holds on to its gun longer, keeps it on
   the player while it staggers and fires nothing that does not lie on him. It fires from the floor, crawls to a gun
   it dropped, takes the ankle of a player who comes too near.
3. **It respects** `ai_disabled`, `ai_ignoreplayers` and `notarget`. Off: `mmdhl_active_ragdoll_hostile` 0.
4. **Whoever lies, lives and has somebody or something on it fights**: two or three bouts with pauses, hands at the
   ankle, heels in the ground, then the throw. A player feels small shoves and a sway of the view and stumbles off to
   one side while it rolls to the other. From under what does not go (heavier than some 180 kg, frozen, back within
   12 s, a player with the setting at 0) it comes out sideways. The badly hurt give up, the dead do nothing. How much
   a player feels: `mmdhl_active_ragdoll_push`.

## Consequences

- In the game, 600 units away and hit every 6 s, one attacked or closed in for 88 % of the time and 57 % in a later
  run in which every blow counted, instead of 32 %.
- Below 140 units a second upward the game keeps a player on the ground, so the hop off a body is 18 units and cannot
  be smaller.
- A hostile one costs one ray a second while it moves and one a look while it stands.
- Add-on weapons are aimed by the body but fired only when the NPC is itself again.
