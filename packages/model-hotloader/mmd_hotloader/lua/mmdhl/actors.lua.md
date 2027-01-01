# actors.lua

Shared Model Hotloader actor and player-model registration. It maps imported character rigs to the game's NPC,
player and ragdoll entities, registers actor net channels and hooks, and computes NPC health. `NPCHealth` uses a
spawn request's explicit value first, then the legacy userinfo/local-host setting when available.

Loaded by the Model Hotloader autorun; no standalone command or exit code. Inputs are registered rigs, entities,
player choices and spawn options. Side effects include entity models, networked actor identity, hooks and messages
to a server running the Hotloader; it does not send an NPC-health userinfo value at join.

When a corpse inherits an actor's model, the host notes it in [the carrier list](carrier.lua.md)
as soon as it has the identity. The hair and clothing physics can then find it in the same tick.
For a local corpse the client copies the source's verified rig key even if its manifest
is still arriving. Earlier helpers can use the original networked key and a
face-only descriptor with no identity fields. They keep its original scale
and flex weights. A conflicting asset or key prevents the transfer.

A player model's parts ([ADR 0438](../../../../../docs/decisions/0438-a-player-model-keeps-its-body-group-preset.md),
GitHub issue 47): the server asks the player's client which preset its player model shows (`mmdhl.AskPlayerParts`,
the `mmdhl_player_parts` message) when it attaches a character without parts (a player model selector's choice, the
next map, `mmdhl.SetPlayerModel` without parts); the client answers with `bodygroups.lua`'s `mmdhl.PlayerModelParts`
and says it again when the character's presets change while it is the player model (`mmdhl.PlayerPartsChanged`);
the server keeps the answer as the selection's `options.bodygroups` (one message a tenth of a second, at most 512
parts, only for the player's current player-model character). After a pass over every bodygroup from
`cl_playerbodygroups` (`mmdhl.PlayerPartsSwept`, called by `materials.lua`) the preset goes back on the next tick
when the parts are what `cl_playerbodygroups` gives.

A published entry (`mmdhl.actorRegistrations[model]`: `rig`, `arms`, `lazy`) holds briefs of its carriers, not their
manifests ([carrier.lua](carrier.lua.md), ADR 0515). `mmdhl.ReadyActor`, the hooks `MMDHLCanSetPlayerModel` and
`MMDHLActorCreated` and every attachment get the manifests, decoded at the character's first real use. The entries are
also kept by asset, so a character is compared with its own other entries, not with everyone's.

The NPC tab and the player-model selector show one entry of a character for each role, voice and size
([ADR 0560](../../../../../docs/decisions/0560-one-entry-of-a-character-in-a-size.md)): `mmdhl.NewerActor(rig)` gives the
registration that replaces this one there, a newer rig generator's or, of one generator's, the one the native module
prepared last (the time of `names/rigs/<key>.json`). The server keeps every one registered, for saves and dupes.

A guest of somebody else's server is told of its saved characters and fetches none for that
([ADR 0584](../../../../../docs/decisions/0584-a-guest-fetches-the-characters-that-stand-there.md)): `mmdhl.SendActorRegistration` sends a brief
with each registration, and one whose files are not on the guest's computer is listed from it by name (`rig.absent`), with nothing mounted or
asked for. A client-side model of such a one (a menu's preview) asks for it; `MMDHL.CharacterFetched` makes the entry ready. The hands of the
player model the guest wears are asked for once a second until they are there. In single player and for the host nothing of this applies.

When Face Poser has frozen a live expression, the temporary edit belongs to the selected entity.
The shared handoff helper uses the pre-capture weights and scale for both ordinary corpses and Active Ragdoll
stand-ins. A client-only corpse reads the same baseline from the entity. Other choices, including unrelated morph
edits made since selection, continue to follow the source. See [Face Poser](faceposer.lua.md).

When an active body dies, the death event keeps the existing binding if the former actor,
life generation and asset still match. The body retains its fitted rig, current material edits,
client physics and damage. A fresh corpse still inherits the actor's presentation.
