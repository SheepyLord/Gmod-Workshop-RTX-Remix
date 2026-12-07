# 0371. A Hotloader server is told the choices it reads without a request

- Status: Accepted 2026-12-07, from the review the user asked for before the upload ("fix potential issue you
  found").
- Supersedes the last sentences of [ADR 0345](0345-enhancement-settings-travel-with-actions.md)'s decision 1 ("a
  remote tool still uses its server's tool protocol/defaults", "A server with an older Hotloader may use defaults for
  an action that did not carry its preference") for servers that run this version of the Hotloader. Its goal stands:
  a server that does not run the Hotloader learns none of these preferences.

## Context

ADR 0345 made seven Model Hotloader preferences client-local, so they no longer reach every server as player
userinfo. Most travel with the request that uses them (a character spawn, a library prop, a separated piece). Two
uses have no request of the player's to travel with:

- The **Static Prop tool's click** runs on the server, which read the tool's collision, gravity and surface choices
  with `GetClientInfo`. Those three ConVars are created client-local before the tool framework creates its own, so
  for every player who is not the host the server read nothing and placed with the defaults. The tool's panel still
  offered the three choices; on another player's server they did nothing (the changelog said so).
- **`mmdhl.NPCHealth(p)`** without an explicit value (an NPC given a character outside the library's request) read
  the saved NPC health from userinfo and now found none.

## Decision

A client tells a server that runs the Hotloader these four choices in one small message:

- The names are `mmdhl_prop_collide`, `mmdhl_prop_gravity`, `mmdhl_prop_physprop` and `mmdhl_npc_health`
  (`mmdhl.SyncedSettings`). The preferences that travel with their request are not among them.
- The channel is `mmdhl_player_settings`. The client sends only when the server pooled that name, which only a server
  running this Hotloader does, never in single-player: two seconds after the map starts and half a second after one
  of the four changes.
- The server keeps the four values per player (`ply.mmdhlSettings`): only those names, values of at most 64
  characters, at most one message every 0.2 s. `mmdhl.PlayerSetting` answers an old client's userinfo first, then
  what the client told, then a local host's own ConVar, then the default. The tool's click asks it before the tool
  framework.
- Values are validated where they are used, as before: collision and surface against the Hotloader's lists, the
  health clamped by `mmdhl.NPCHealth`.

## Consequences

- On another player's server that runs the Hotloader, the Static Prop tool places with the player's choices again,
  and a saved NPC health applies to every character NPC.
- A server with an older Hotloader has no such channel: there the three tool choices and the health outside a
  request stay at the server's defaults, as ADR 0345 left them.
- No preference is player userinfo again, and a server without the Hotloader receives nothing.
- On a server that blocks client Lua and does not run the Hotloader, the package's Hotloader is not loaded at all
  ([ADR 0365](0365-no-model-hotloader-on-servers-that-block-client-lua.md)); a server that runs it sends its own
  client files, this one among them.

## Verification

`hotloader_server_harness.lua`: `userinfo` (a told choice is kept for that player only; a name outside the four and
an oversized value are not; a second message within the pace is dropped; old userinfo still wins), `settings_sync`
(the real `settings.lua` as the client: nothing sent to a server without the channel or in single-player; the four
choices after the join and after a change; no callback for a choice that travels with its request) and
`prop_tool_settings` (the real tool: another player's click places with what their client told; a client that told
nothing falls back to the tool framework). Not tested in a game with two players.
