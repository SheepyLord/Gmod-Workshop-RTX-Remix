# actors.lua

Shared Model Hotloader actor and player-model registration. It maps imported character rigs to the game's NPC,
player and ragdoll entities, registers actor net channels and hooks, and computes NPC health. `NPCHealth` uses a
spawn request's explicit value first, then the legacy userinfo/local-host setting when available.

Loaded by the Model Hotloader autorun; no standalone command or exit code. Inputs are registered rigs, entities,
player choices and spawn options. Side effects include entity models, networked actor identity, hooks and messages
to a server running the Hotloader; it does not send an NPC-health userinfo value at join.

A player model's parts ([ADR 0438](../../../../../docs/decisions/0438-a-player-model-keeps-its-body-group-preset.md),
GitHub issue 47): the server asks the player's client which preset its player model shows (`mmdhl.AskPlayerParts`,
the `mmdhl_player_parts` message) when it attaches a character without parts (a player model selector's choice, the
next map, `mmdhl.SetPlayerModel` without parts); the client answers with `bodygroups.lua`'s `mmdhl.PlayerModelParts`
and says it again when the character's presets change while it is the player model (`mmdhl.PlayerPartsChanged`);
the server keeps the answer as the selection's `options.bodygroups` (one message a tenth of a second, at most 512
parts, only for the player's current player-model character). After a pass over every bodygroup from
`cl_playerbodygroups` (`mmdhl.PlayerPartsSwept`, called by `materials.lua`) the preset goes back on the next tick
when the parts are what `cl_playerbodygroups` gives.
