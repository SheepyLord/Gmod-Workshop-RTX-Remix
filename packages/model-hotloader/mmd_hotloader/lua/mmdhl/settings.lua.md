# settings.lua

Shared Model Hotloader spawn defaults. The client creates saved, local-only settings for frozen spawns, collision,
secondary physics and NPC health. `GetGlobalSettings`, `WithSpawnDefaults` and `PlayerSetting` return validated
choices to the library and server. A listen host can read its own client values in-process; old clients' userinfo
is still accepted. An unrelated server receives choices only in an explicit spawn or tool request.

Loaded by the Model Hotloader autorun; no command-line usage or exit code. Inputs are client ConVars, the requesting
player and optional spawn settings. Side effects are local ConVar creation and client change hooks; this file sends
no network message by itself.

Since ADR 0371 a client also tells a server that runs the Hotloader four choices its Lua reads without a request of the
player's (`mmdhl.SyncedSettings`: the Static Prop tool's collision, gravity and surface, the NPC health): one message
on `mmdhl_player_settings`, sent only when the server pooled that name, two seconds after the map starts and half a
second after one of them changes, never in single-player. The server keeps them per player (only those names, values
of at most 64 characters, one message every 0.2 s), and `PlayerSetting` answers old userinfo, then what the client
told, then a local host's own ConVar, then the default.
