# active_eeer.lua

`E.Claim` clears competing EEER motion and eye or facial ownership on managed characters. `E.Release` gives up that ownership on handback or cleanup. The active face owns hit expressions by default. The host can allow EEER facial animation between reactions with `mmdhl_active_ragdoll_face_eeer`.

The Dynamic Active Ragdoll beside Enhanced Entity Animation and Expression Response (EEER, the Workshop item
3667904171 of this project's owner), on a server that has it
([ADR 0325](../../../../../docs/decisions/0325-active-ragdolls-arms-at-rest-hands-that-close-hits-where-they-land-and-eeer.md)):
experimental, off by default. The server's alone: [active.lua](active.lua.md) includes it past its client part, keeps
its wrappers in place every two seconds while the switch is on (EEER may load after it) and takes them away when the
switch goes off. Where EEER is not, nothing here does anything. It is never sent to a client.

EEER gives living NPCs, and the ragdolls the game makes of them, faces, eyes, fingers and motion of their own. Two of
its ways meet this feature's:

- A character the engine moves waits hidden, and EEER's faces for its hits went to the NPC nobody sees. active.lua
  puts what changes on a waiting NPC's face on its body (its `face`, for every add-on or scene that gives faces).
- A corpse the engine moves as it dies is told to add-ons (active.lua's `died` runs `CreateEntityRagdoll`), so EEER
  takes it for its own, and its death stiffness, its activity's continuation, its twitches, its masses and damping,
  its velocity clamp and its collision filter acted on the body in every physics step the engine moved it.

So, while the engine has a body (`M.EngineHas`), EEER's support for that body waits, and EEER's own check every half
second gives the body its support once the engine has let it go (its faces, grips, twitches and the rest, as on any
corpse of EEER's). EEER's code is not changed: its functions are global, and its own code calls them by those names.

## What it has

- **`E.Present()`**: whether EEER is there (its `RPE_RegisterSpawnedRagdollSupport` and `RPE_ConfirmRagdollOrigin`).
- **`E.Wrap()`**: wraps what is not wrapped yet, and returns whether EEER is there. The functions of `E.FUNCTIONS`
  (`RPE_RegisterSpawnedRagdollSupport`, `RPE_ApplyRagdollPhysTable`, `RPE_StartDeathStiffController`,
  `RPE_RegisterRagdollCollisionFilter`), each with the ragdoll as its first argument, return `false` for a body the
  engine moves and are EEER's own for any other; so do its wound grab (`RPE_WOUND_GRAB.trigger`, a pull on a corpse's
  hands at each hit) and its velocity clamp's hook (`CreateEntityRagdoll`, `RPE_VelClamp_Register`). A function EEER
  defines again (a Lua reload) is wrapped again.
- **`E.Unwrap()`**: EEER's own functions and hook back, where they are still the wrappers.
- **`E.Wrapped()`**: the current number of wrapped functions and hooks.
- **`E.Dying(rag)`**: for a corpse the engine moves as it dies, before add-ons are told of it: EEER's own marks that
  its death motion, its activity's continuation and its stiffness are done (`RPE_DeathMotionConsidered`,
  `RPE_ActivityContinuationConsidered`, `RPE_DeathStiffStarted`). The engine's dying was that.

Tested outside the game by [`tools/tests/hotloader_active_harness.lua`](../../../../../tools/tests/hotloader_active_harness.lua.md)
(scenario `round5`, with EEER's functions as stand-ins that count what they are asked).
