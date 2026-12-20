# 0438. A player model keeps its body-group preset

- **Status** Accepted 2026-12-20 (package only), GitHub issue 47: "while the changes apply to NPCs, the player model
  doesn't pick up the modified bodygroups and stays in its default state"; the owner's answer "It will be patched
  soon."
- **Scope** The Model Hotloader's `materials.lua` (a pass over a player model's bodygroups), `actors.lua` (the
  player model's parts on the server, the client's answer), `bodygroups.lua` (which preset a player model shows),
  `ui.lua` (Use as player model keeps the panel's preset), a test.

## Context

A body-group preset (the library's Body groups window: each part shown or hidden, saved by name, one of them the
default) is the player's own data, kept in the client's library settings. A spawn from the library's panel sends the
preset chosen in its Body group menu (the default preselected) with the request as an array of booleans
(`options.bodygroups`), and the server applies it once with `mmdhl.ApplyBodygroupState`: each part is a carrier
bodygroup (the engine's up to 31, the rest networked by index), so everyone sees the same parts. Ragdolls and NPCs
keep it. A player model is the player entity itself, and two things undid it:

1. **Every bodygroup set again from `cl_playerbodygroups`.** Sandbox's player class at each spawn, and Enhanced
   PlayerModel Selector whenever it applies a model, set each bodygroup of the player model from the player's own
   bodygroup setting, `"0"` for most players: every part as authored. The Model Hotloader's own client asks Enhanced
   PlayerModel Selector to apply the model 0.2 s after a selection, so with that add-on (one of the most used on the
   Workshop) the preset was gone a moment after Use as player model. Reproduced in the PoC on 2026-12-20 with
   Character A (a placeholder for an imported test character), whose default preset hides parts 9-11, markings on the
   belly like the one in the issue's screenshots, among others: 0.3 s after Use as player model the player showed the
   authored parts on the client and the server, the markings drawn; after a respawn the preset was back (the
   Hotloader's own restore runs after the gamemode's).
2. **A character chosen any other way has no preset.** Sandbox's player model selector, Enhanced PlayerModel Selector
   and the next map (the server keeps a player's selection for one map) reach the character through
   `AttachRegisteredPlayer`, which attached it with no parts at all: the presets are on the player's client. In the PoC
   the forgotten selection and a respawn gave the authored parts.

## Decision

1. **The preset goes back on after such a pass.** `materials.lua`'s `SetBodygroup` wrapper sees a pass begin: group 0
   (the carrier's single-model group, which nothing else sets on its own) set on a player. On a Model Hotloader player
   model with a chosen preset, `actors.lua` checks the next tick whether the parts are what `cl_playerbodygroups` gives
   and, if so, applies the preset again. A tool that sets one part, or a pass that sets other parts on purpose, keeps
   them.
2. **The client says which preset.** The server asks (`mmdhl_player_parts`, the character's asset id) when it attaches
   a character without parts: a selector's choice, the next map, another add-on's `mmdhl.SetPlayerModel` without
   parts. The client answers with its preset for that character as an array of booleans (none: the authored look, and
   the gamemode's `cl_playerbodygroups` applies as before), and the server keeps it as the selection's
   `options.bodygroups`, which the respawn restore applies too. The server takes an answer only for the player's current
   player-model character, at most ten a second, at most 512 parts.
3. **Which preset.** The one chosen in the panel's Body group menu the last time the character was used as the player
   model (the library entry's `playerBodygroups`: a name, `''` for the authored look, `false` when that choice was the
   default), else the character's default preset; a preset deleted since falls back to the default
   (`mmdhl.PlayerBodygroupPreset`). So a player model gets the preset a ragdoll or an NPC from the same panel gets, and
   keeps it at the next map.
4. **A preset changed while in use.** When the Body groups window saves the presets or the default of the character
   that is the player's own player model, the client sends its parts again and the model changes at once. NPCs and
   ragdolls already spawned keep theirs, as before.

## Consequences

- The player model shows the chosen preset after Use as player model, after respawns, with Enhanced PlayerModel
  Selector, when chosen with a player model selector and at the next map; other players see the same parts.
- The player's `cl_playerbodygroups` (the selectors' Bodygroups tab) still applies to a Model Hotloader player model
  whose preset is the authored look; with a preset chosen, the preset wins.
- On a server that runs the Model Hotloader the answer travels as one small message; a server without it is never
  sent one (the client checks that the message is pooled).
- Not changed: an NPC spawned from the spawn menu's NPC tab (not the library's panel) still gets the authored parts,
  since that path sends no preset either.
- Tests: `tools/tests/test_hotloader_player_parts.py` (the pass and the preset after it, the answer's checks, the
  client's choice of preset and its answer, the panel's kept choice); each scenario fails on the code before this
  decision.
