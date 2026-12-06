# settings.lua

Shared Model Hotloader spawn defaults. The client creates saved, local-only settings for frozen spawns, collision,
secondary physics and NPC health. `GetGlobalSettings`, `WithSpawnDefaults` and `PlayerSetting` return validated
choices to the library and server. A listen host can read its own client values in-process; old clients' userinfo
is still accepted. An unrelated server receives choices only in an explicit spawn or tool request.

Loaded by the Model Hotloader autorun; no command-line usage or exit code. Inputs are client ConVars, the requesting
player and optional spawn settings. Side effects are local ConVar creation and client change hooks; this file sends
no network message by itself.
