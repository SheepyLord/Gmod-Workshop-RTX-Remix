# mmd_lazy_load_harness.lua

LuaJIT harness for R13-A's load-on-first-use regression, invoked by
[test_mmd_lazy_load.py](test_mmd_lazy_load.py.md). Arguments: the generated production snippet, the
packaged `lua/mmdhl` folder, and one scenario: `server_none`, `server_budget`, `server_convar`,
`server_first_use`, `server_fallback`, `server_map_change`, `server_forget`, `server_dedicated`,
`server_hosted`, `client_host`, `client_remote`, `server_workshop_update`, `client_workshop_choice`,
`server_one_look` (a mounted file is looked for once a frame, a missing one each time), `server_held_manifest` (a carrier's
manifest that the realm holds is not decoded again), `server_briefs`, `server_old_rig`,
`server_missing_carrier`, `server_index_damaged`, `client_briefs`, `client_joining` (the last
six: ADR 0515), `server_tells_a_guest` or `client_missing_carrier` (ADR 0584).

`server_workshop_update` reads the host's Workshop state and refits its saved Citizen, player and
hands. It checks the registered NPC spawn, the previous player selector, exact recent timestamps
and an unrelated rig. The duplicator loads the old model and materials in single player. After a
server withdraws the old approval, a paste uses the approved revision. With both approvals gone
it fails. `client_workshop_choice` waits for the new player model to register and respects a later
manual selection.

The fixture library has four characters (archives of 500, 700, 4000 and 300 MiB), one with a player
model and its arms, saved approvals and a use record. Disk reads and writes, `game.MountGMA`,
`util.PrecacheModel` (which refuses a model that is not mounted), list and player-model entries,
network messages, ConVars, timers and entities are instrumented; binding (native attachment and
appearance) is reduced to its boundary, as in the R12-A harness. `server_map_change` reloads the four
files with the engine's own `SetModel`/`PrecacheModel`/`IsValidModel`, as a new map's Lua state has
them.

[ADR 0326](../../docs/decisions/0326-a-game-a-player-hosts-makes-no-saved-character-ready-ahead.md): a game a player
hosts (the harness's default, `game.IsDedicated()` false) makes no saved character ready ahead; a dedicated server
makes the chosen ones ready at the map's start, and `dedicated()` switches the harness to one. `server_budget`,
`server_fallback` and `server_map_change` check the chosen set on a dedicated server; `server_convar` that the
override readies nothing in a hosted game and the newest at once on a dedicated one; `server_dedicated` the map
start's readiness there; `server_hosted` that in a hosted game every entry is published from metadata, nothing is
mounted or precached, no timer starts and the warm queue of ADR 0238 is gone, nothing is made ready while the map runs,
the console line says so, and a first use still makes a character (a player model with its arms) ready. Writes stdout only. Exit 0 with `PASS <scenario>`, otherwise nonzero with the failed assertion.
