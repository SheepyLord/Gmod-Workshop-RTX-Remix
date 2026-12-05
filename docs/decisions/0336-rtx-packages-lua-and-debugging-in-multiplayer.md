# 0336. RTX packages' Lua and debugging in multiplayer

- **Status** Accepted 2026-12-03: the user's decision to widen [ADR 0052](0052-scoped-rtx-multiplayer-bootstrap.md)'s
  boundary, after the field investigation of the sun on a server: "I decide to widens ADR 0052's boundary and allow to
  build a general Lua runner for servers to facilitate debug [...] the remaster's Lua should also run on servers, the RTX
  client module would need to accept other verified packages as well as the RTX item. Weighting the risk, a user was
  already warned and accepted this when trying to join multiplayer." Then, asked which packages and which debug path:
  "Any subscribed item that is a rtx package" and "Reports + unsigned probes (when game running only), but not ones in
  addons/"; and "the general Lua runner should still be gated, not possible for user to run any lua they want", "we don't
  want user to run everything in [...]\garrysmod\addons", "Another user's AI agent should still be able to debug on
  their client." **Amended by [ADR 0343](0343-the-rtx-package-is-server-invisible.md):** the reports and probes exist
  only in single-player and on a listen host, and the catalog's scripts register nothing a server-side Lua probe can
  use against the player.
- **Amends** ADR 0052: the forced-source catalog accepts more owners than `gmod-rtx-remix`, and a generic source
  evaluator exists, behind the rules below.
- **Scope** The RTX client module (`loader/client`: `catalog.cpp`, `module.cpp`, `bootstrap.lua`;
  `gmsv_nlrtxclient_win64.dll`, which ships in the fixes part) and the companion (`nativeloader_debug.lua`; the sky's
  status as a function). No loader change: the client module is the package's.

## Context

On a server with `sv_allowcslua 0` the game runs no local add-on's client Lua. ADR 0052 made the RTX package's own Lua
run there anyway, through the client module's verified catalog, and nothing else. The user's gm_construct remaster, a
content package from their Workshop item, deploys its Lua add-on (`garrysmod/addons/gm_construct_rtx`) with the loader,
and in single player that Lua sets the map's Remix lights, settings, sky handling and texture categories. On a server it
never ran: the field game on a community server on 2026-12-03 showed the map lit by sky light alone. The user took that
for the cause of what other players report.

The same investigation showed what an agent can see of a running game on a server: GMod does not run `lua_run_cl` there,
`con_logfile` writes nothing and `lua_run_menu` is absent, so the only views were screenshots of the console and the
package's own console commands. (Live probing: [sky-qol-report.md](../handover/sky-qol-report.md) and this decision's
report, [mp-lua-report.md](../handover/mp-lua-report.md).)

## Decision

### Other RTX packages' Lua in a server's client realm

- The catalog takes, after the RTX package's files, the add-on Lua (`garrysmod/addons/<add-on>/lua/**.lua`) of every
  other package of the committed generation that is **an RTX package from a subscribed Workshop item**: its manifest has
  `requires_remix` (its add-on folders are hidden from sessions without RTX, ADR 0013) and the loader deployed it from
  `<...>/workshop/content/4000/<item>/` (the loader takes content packages only from subscribed items, ADR 0027,
  ADR 0111). Packages from `config.json`'s local and development folders never qualify: anyone can point those at a
  folder of their own Lua. A plain Lua add-on in `garrysmod/addons` is no package and never runs this way.
- Every file is checked against the journal's size and SHA-256 as the RTX package's are; another package's file may be
  up to 8 MiB (the remaster's sky data is 2.2 MB), the snapshot as a whole 128 MiB.
- Another package is left out whole, with why, when any of its files fails a check, it uses an add-on folder of the RTX
  package's, or a name collides; the RTX package keeps its payload in every case. Automation that accepts arbitrary
  source (`rtx_agent`, the Model Hotloader's debug file) stays out for every package.
- Other packages' files never reach the menu realm: the menu scripts, the menu's file reader and the client prelude take
  the RTX package's files alone.
- The bootstrap runs all owned scripts in GMod's own order (shared autoruns, then client autoruns, by path), so a
  package's Lua meets the RTX package's globals as in single player. The module's status line counts the other packages
  (and those left out), `NativeLoaderRTXClient.Status()` lists them (`packages`, `skipped`), and the client realm's
  `NATIVELOADER_CLIENT_PAYLOAD.packages` names those that joined.

### Debugging any client: reports and unsigned probes

- `nativeloader_debug_report [all|session|sky|lights|remix]` writes read-only reports to
  `data/nativeloader_debug/reports/`: the session (map, the server's `sv_allowcslua` and `sv_cheats`, the rendering
  cvars, the verified payload's record with its packages, errors and missing channels; a player count, no names), the
  sky's status and every option it last gave Remix, the map lights, `rtx.conf`'s values. Anyone's agent can use them.
- `nativeloader_debug_run <name>` runs `data/nativeloader_debug/probes/<name>.txt` once in the client realm, unsigned,
  gated as the user chose:
  - **only while the game runs**: the file must have been written after this game started, so a probe kept from an
    earlier start never runs;
  - **never from `addons/`**: only that folder, a name of letters, digits, `_` and `-`, never a Lua path;
  - only when the command is typed or sent, never by itself; at most 1 MiB; one at a time; each run is announced on the
    console. Its prints and `debugout(...)` go to `data/nativeloader_debug/out/<name>.txt`.
- The probe has the client realm's whole Lua. That a player can run Lua of their own this way on a server that refuses
  client Lua is the risk the user weighed and accepted (players are warned before multiplayer, ADR 0116, ADR 0133).

## Consequences

- The gm_construct remaster's lights, settings, sky handling and texture tags run on servers as in single player, and so
  does any RTX map or content package's Lua from a subscribed item.
- Any Workshop author can ship an RTX package whose Lua then runs on servers for its subscribers, and any player can run
  a probe: the client module's gate is the subscription and the probe's rules, not a project signature. Server rules
  about client Lua still apply to the player.
- An agent can debug a client on any server without the server's consent: write the probe while the game runs, send the
  command, read the output; reports need no file. [`nativeloader_debug.lua.md`](../../companion/nativeloader/lua/autorun/client/nativeloader_debug.lua.md)
  has the steps.
- Tests: `test_catalog.cpp` (other packages in and out, refusals left out whole), `test_module.cpp` (menu realm and
  prelude stay the RTX package's), `mp_bootstrap_harness.lua`'s `other_package`, and `debug_commands_harness.lua`.

## Alternatives

- **Listed items only** (Workshop ids the RTX package names): users could not add their own, but every new remaster
  would wait for a package update. The user chose any subscribed RTX package.
- **Signed probes** (the project's key, one machine, a few hours): a player could run nothing the project did not sign,
  but no other user's agent could debug on its own. **Read-only reports only**: no code from outside the package, but no
  experiment either. **Sandboxed Lua**: hard to make airtight in GMod. The user chose reports and unsigned probes with
  the two rules above.
- **A developer's SteamID64 compiled into the package**: too strict and confusing (the user), and it would publish an
  account id.
