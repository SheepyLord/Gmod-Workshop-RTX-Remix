# 0542. Riding the waves, standing on the water

- **Status** Accepted 2026-12-24, in the round "alive".
- **Scope** RTX Water's `cl_ride.lua`, `sv_ride.lua` and `sh_stand.lua`, with `BodyWater` of its native core
  ([0543](0543-rtx-waters-core-the-same-waves-for-less.md)). Package only.

## Context

Source's water is flat and still to its physics: bodies floated in our waves like nails in a board.

## Decision

1. **Riding.** The core tells the height and speed of the water under each body (`BodyWater`). Where this computer
   also runs the game the client sends it to the server, 30 times a second, for at most 16 bodies whose water moves,
   and only as long as something has stirred the water in the last 12 s: what floats makes small waves itself, and
   carried by those it would never come to rest.
2. **The server adds what the engine's flat sum leaves out**: the lift `g * level / draft`, a pull along the slope, a
   drag towards the water's speed, to each part at the surface, fading with depth, 16 parts of a body a tick in turn.
   Messages of anybody but the host are ignored, and one is good for 0.15 s. Bodies held by the physics gun, frozen,
   driven by the active ragdolls' engine, and vehicles are left alone.
3. **Standing.** An invisible plate just under the surface collides with the chosen one alone and follows. Whose it is
   stands before it asks which pairs collide, `CollisionRulesChanged` follows at once, and the hook is there from the
   start and stays: the game's physics breaks when that answer changes while an entity lives.
4. **Who gets the plate.** An NPC's is sent to nobody (`SetNoDraw`): nobody predicts an NPC. A player's goes to that
   player's own computer alone (`SetPreventTransmit` for everybody else, twice a second again for who joins later),
   drawn with `RENDERMODE_NONE`, because their own feet are predicted there; to anybody else it would be a block
   nobody sees.
5. **A player's switch is a wish**: it holds over a death, a clean-up and a change of map, and lets go of who drives
   or flies.

## Consequences

- In somebody else's game nothing rides. A core without `BodyWater` leaves things as they were.
- Standing yourself is for your own game or an admin; characters go by `CanProperty`.
- Not tried with a second player.
