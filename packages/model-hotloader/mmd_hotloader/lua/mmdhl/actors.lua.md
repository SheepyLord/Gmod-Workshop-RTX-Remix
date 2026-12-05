# actors.lua

Shared Model Hotloader actor and player-model registration. It maps imported character rigs to the game's NPC,
player and ragdoll entities, registers actor net channels and hooks, and computes NPC health. `NPCHealth` uses a
spawn request's explicit value first, then the legacy userinfo/local-host setting when available.

Loaded by the Model Hotloader autorun; no standalone command or exit code. Inputs are registered rigs, entities,
player choices and spawn options. Side effects include entity models, networked actor identity, hooks and messages
to a server running the Hotloader; it does not send an NPC-health userinfo value at join.
