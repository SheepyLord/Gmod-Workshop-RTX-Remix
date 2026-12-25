# test_mmd_lazy_load.py

R13-A ([ADR 0099](../../docs/decisions/0099-saved-characters-load-on-first-use.md)): saved NPC and
player-model characters are published from metadata and load at their first use; on a dedicated server the most
recently used are made ready at the map's start, in a game a player hosts none ahead
([ADR 0326](../../docs/decisions/0326-a-game-a-player-hosts-makes-no-saved-character-ready-ahead.md)). Runs
[mmd_lazy_load_harness.lua](mmd_lazy_load_harness.lua.md) with LuaJIT through unittest discovery, once per scenario.

WU adds server reconciliation and client player-selector scenarios. They cover the server's
published rigs, recent history, save restoration, multiplayer approvals and the delayed
registration of the revised player model. [Assertions](mmd_lazy_load_harness.lua.md)

Builds one snippet of production code (the real `mmdhl.MountPackage` from `autorun/mmdhl.lua`,
`RememberRig`/`ForgetAssetRigs` from `carrier.lua` and `GetRigForModel` from `materials.lua`) and lets
the harness load `actors.lua` (with the ready set, `mmdhl.readiness`), `persistence.lua` and (server)
`sharing.lua` whole. A second test checks that the map-start restoration hands every saved entry to
`mmdhl.RestoreActors`, and that no new bundled Lua file was added (the companion's render guard
lists every bundled Lua path, ADR 0086).

R13-A also added load-time stubs for the two server ConVars (`CreateConVar`, `cvars`, `FCVAR_NONE`)
to the R10-H and R12-A harnesses ([mmd_morph_harness.lua](mmd_morph_harness.lua.md),
[mmd_reimport_harness.lua](mmd_reimport_harness.lua.md)), which load `actors.lua` too.

Scenarios: no memory profile (nothing mounted or precached, every entry published), a profile's
count and MiB cap (the newest that fit; an oversized one passed over), the ConVar override applied at
once, first use through `SetModel` (the NPC tab, the player's model with its arms) and through
`util.PrecacheModel`/`util.IsValidModel`, the use record and its fallback (the native module's name
records), a map change, deletion, and the client: host entries published without mounting, names
renewed without mounting, menu icons that never give `ModelImage` a model nobody showed, a
`ClientsideModel` preview mounting its carrier, and a remote client that still mounts at registration.
From [ADR 0326](../../docs/decisions/0326-a-game-a-player-hosts-makes-no-saved-character-ready-ahead.md): in a game a
player hosts no character is made ready ahead, not at the map's start and not while it runs (`server_hosted`; ADR
0238's queue is gone), and the chosen ones are made ready at once on a dedicated server (`server_dedicated`).

From ADR 0515, briefs instead of whole manifests: `server_briefs` and `client_briefs` (a map's start decodes each
saved carrier once, the next one none; the same menus; changed, new and removed carriers), `server_old_rig` (a save or
duplicate that names a carrier no menu lists, `PrimeRig`), `server_index_damaged` (sixteen damaged or lying indexes),
`client_joining` (a remote client with forty carriers holds sixteen whole ones at most, and those in use),
`server_missing_carrier` (a save, a duplicate, `SetModel` or a new NPC that names a carrier this computer does not have, or
no longer has: refused in the words it always was, the entity made for a paste removed, nothing listed, mounted or
written).

From ADR 0584, `server_tells_a_guest`: a registration carries a brief for a guest and none for the host's own client;
`client_missing_carrier`: a remote client is told of a hundred characters whose files it does not have. They stand
in its menus by name, nothing is asked for or mounted; what is no brief of a carrier this module loads is not listed; one that a
menu shows is asked for; one that stands there is looked for once a frame and is ready as soon as its files have come.

Writes the snippet to a temporary folder in `out/tmp` and removes it. No game or installed data is
touched. Requires LuaJIT (otherwise one explicit skip). Exit 0 on pass, nonzero on an assertion, a Lua
error or a timeout.
