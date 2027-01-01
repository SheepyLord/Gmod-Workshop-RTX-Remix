# 0777. Set the NPC owner before spawning its body

31 December 2026 UTC · Proposed · Dynamic Active Ragdoll

## Observation

A stationary citizen could run several metres and fall when an add-on
asked the active controller to take over without a hit. In one test the
body travelled 4.16 m before the normal stagger limit ended its recovery
attempt. The same pose on a separately spawned ragdoll stayed upright.

On the public game build, the server created a physics_npc_solver for the
exact NPC and its temporary ragdoll in the takeover tick. The following
tick showed that pair in separation mode. The pelvis moved 81.86 inches
from the spawn point within the 2.3-second observation. Turning off the
NPC's physics shadow after takeover came too late.

## Why order matters

Valve's Source SDK shows how physics filters [an entity and its owner](https://github.com/ValveSoftware/source-sdk-2013/blob/master/src/game/server/physics.cpp#L477-L482).
An NPC overlapping a movable physics object can [queue a separation request](https://github.com/ValveSoftware/source-sdk-2013/blob/master/src/game/server/physics.cpp#L889-L942)
that the engine [processes later](https://github.com/ValveSoftware/source-sdk-2013/blob/master/src/game/server/physics.cpp#L804-L818).
The [solver attaches to the physics objects](https://github.com/ValveSoftware/source-sdk-2013/blob/master/src/game/server/physics_npc_solver.cpp#L115-L131)
and [accelerates them away from the NPC while they overlap](https://github.com/ValveSoftware/source-sdk-2013/blob/master/src/game/server/physics_npc_solver.cpp#L270-L321).
This explains why a body can keep accelerating without a visible NPC contact.

## Decision

In [takeNPC](../../packages/model-hotloader/mmd_hotloader/lua/mmdhl/sv_active.lua.md),
move the existing owner assignment ahead of Spawn. The new body deliberately
occupies the NPC's space. This order preserves the NPC's ground traces and
prevents the pair from being selected for separation. The player remains
the creator. The NPC's collision state, contact rules for other objects,
pose, impulses and balance limits stay unchanged.

## Checks

With early ownership alone, the matched 15 ms trial recorded no paired
solver. Maximum pelvis displacement fell to 2.56 inches and the NPC
regained control in 1.425 seconds. Nine further trials across three rigs,
varied headings and different takeover times all returned mobile NPCs
at their original health in 1.050 to 1.575 seconds. No paired solver
appeared and maximum displacement was 3.71 inches.

The [server fixture](../../tools/tests/character_control.lua.md) checks
ownership at Spawn, handback, failed creation and release on death.
