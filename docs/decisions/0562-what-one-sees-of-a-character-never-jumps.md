# 0562. What one sees of a character never jumps, and nobody alive is invisible

- **Status** Accepted 2026-12-24, in the round "alive": the user's "the ragdoll teleport to the get up NPC state after
  a while" and "Avoid spawn invisible".
- **Scope** The Model Hotloader's `mmdhl/seen.lua`, `active_ways.lua`, `active_glide.lua`, `active_ground.lua` (new)
  and the other `active*.lua`; points 2 to 4 for every character, with the active ragdoll on or off. Package only.
  Extends [0533](0533-active-ragdolls-a-characters-own-muscles.md).

## Context

- The body that stands in for an NPC handed it back standing, from one tick to the next, whenever something could not
  go on: at the third blocked get-up, after a call the engine refused, at a fault, when the feature was switched off,
  when the body was removed. 12 to 53 units at once.
- An NPC that gave its drawn model to its body took it back from the body. When it was itself again where a client did
  not see it, the body was gone with the model, and a mark kept the NPC from ever getting another: alive, armed, solid
  and never drawn (4 of 6 in the build the user played).
- A spawned soldier walked and fired for up to 3.7 s before the client had its model. On a slope the library set
  characters down with a corner of their box in the ground, and the first drop went through the terrain.

## Decision

1. **Nothing is stood up where a body lies.** A get-up that is blocked or fails is tried again, after a look for room,
   for as long as it takes; the character crawls as far as that needs. Whoever stands when the engine cannot go on
   goes over to its animation in 0.35 to 1.7 s; whoever lies becomes the game's own ragdoll and gets up later. When
   somebody removes a body in sight of a player, its NPC goes with it.
2. **A client makes a new drawn model** for an NPC that gave its own away as soon as nobody shows it. A corpse has its
   dead one's at once and names the life it comes from by a number no two lives share. Carriers that differ only in
   physics share a drawn model.
3. **A character that is spawned waits until it is seen**: it stands still, does nothing and cannot be hit until every
   player who could see it has it on the screen, at most `mmdhl_spawn_wait` seconds (4). It is lifted until its whole
   box is free and set on the ground as the game would; one that is inside the world is put where there is room and
   the nearest player sees it.
4. **A watch**, four looks a second on either side, puts right whoever is alive, sent and not drawn, whatever the
   cause, and says so once on the console.
5. **A runner's body begins with a runner's speed.** The game says 0 for the velocity of an NPC that walks; what its
   legs mean to do (`GetMoveVelocity`) counts. The first physics step of a new body forgets that speed and now and
   then the blow, so the 18 bodies are told once more; until that step has been the NPC is drawn and not the body,
   which starts from where the NPC was drawn.
6. **The fall when killed is the active ragdoll's**; what it knows goes with the body (`MMDHLKilled`) to the life
   layer, which has it from the tick the trunk meets the ground.

## Consequences

- The largest step of the drawn hips or head on any way out is 1.3 units (offline; the test allows 4). In the game:
  4,021 looks at 23 spawns on slopes and floors, nobody undrawn; six deadly shots, 0 of 879 pictures without a body.
- A spawn on a slow disk stands a moment longer before it acts. The watch costs nothing while no character is there.
- Beside a wall getting up can take 16 to 35 s: never a jump, but long.
