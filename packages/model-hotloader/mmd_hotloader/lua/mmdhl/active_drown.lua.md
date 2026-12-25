# active_drown.lua

Server part of the Dynamic Active Ragdoll ([active.lua](active.lua.md)), `mmdhl.active.Drown`: a body whose face is under water. How long
she has air, when she gulps and whether she comes back is the life layer's
([life_drown.lua](life.lua.md)); it says so with the hook `MMDHLDrown(ragdoll, stage, x)`, and what the engine's bodies do meanwhile is here.

| Stage | What her body does |
|---|---|
| `hold`, `struggle` (x: how strong this wave is) | On the ground she pushes her chest up on both arms until her mouth is out, 17 inches at most, and is on her feet after 0.7 s if she can. Lying as the game's ragdoll she waits 0.2 s instead of seconds. In deep water she swims ([active_world.lua](active_world.lua.md): upright, as one that treads water, her head's joint some 4 inches over the surface as long as she is able; one that sank to the ground or was getting up down there lets go of it). Under the physics gun she fights at once, tired or not, whatever `mmdhl_active_ragdoll_struggle` says: both hands at what holds her, the legs kicking |
| `gulp` | Unconscious: the game's ragdoll, drifting, or hanging in the beam; nobody gets up |
| `back` | Laid down out of the water she coughs with her whole trunk in fits of two to four, for 4.5 to 7 s, each weaker, lies a little and gets up |
| `gone` | Her NPC dies of it (drowning), by the player whose beam holds her there, else by the world |
| nil | Over. Unconscious, and nobody says any more how it goes with her for 6 s (the life layer was switched off): she comes to by herself |

A blow and a blast at one that swims push it, by 90 newton seconds at most: the engine's own answers to them set its feet on a ground
that is far below and threw it out of the water.

Test: `under_water` in [hotloader_active_harness.lua](../../../../../tools/tests/hotloader_active_harness.lua.md).
