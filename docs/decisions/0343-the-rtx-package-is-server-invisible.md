# 0343. The RTX package is server-invisible

- Status: Accepted 2026-12-05, the user's decision in the task "make the RTX package invisible to servers and
  server-side Lua (nova-defender false positives)".
- **Amends [ADR 0052](0052-scoped-rtx-multiplayer-bootstrap.md):** the Lua the verified catalog runs in a client realm
  registers nothing a server-side Lua probe can use as a cheat signal or a remote control.
- **Supersedes** the debug runners' availability in
  [ADR 0336](0336-rtx-packages-lua-and-debugging-in-multiplayer.md) and
  [ADR 0360](0360-rtx-debug-probes-are-single-player-only.md): neither `nativeloader_debug_report` nor
  `nativeloader_debug_run` is registered on another player's server.
- **Confirms** [ADR 0246](0246-the-directx-level-servers-see.md): the DirectX level answer stays, including the
  readable `NativeLoaderDXLevel` table.
- Package only. The Lua is in the companion (`nativeloader_debug.lua`) and the fixes part (the Poolrooms remaster,
  already on this branch from [ADR 0361](0361-reload-map-remasters-from-the-menu-bar.md)); no loader change.

## Context

Server owners reported false positives in server anti-cheat, in some cases an automatic ban after the console
command `poolrtx_reload`. [Nova Defender 1.12.0](https://github.com/Freilichtbuehne/nova-defender/tree/1.12.0)
reproduced it on a dedicated server: its client payload enumerates `concommand.GetTable()` and reports a name that
contains one of its shared signatures. `x_reload` is a suffix of `poolrtx_reload` and `cfrtx_reload`, so both were
reported as a cheat console command without ever being run. The command-name scan is the only rule in Nova 1.12.0
that our package tripped; its global, convar, module, file, function, hook, runstring, net-scanning, detour and
auto-click rules found nothing.

The investigation and the per-surface audit are in
[server-invisible-plan.md](../handover/server-invisible-plan.md). Three audiences were kept apart: an ordinary
server's Lua (sees userinfo convars, received net messages and the engine's Lua-error lines), a server add-on that
runs Lua on the client (sees the client realm), and a server that runs named commands on the client.

The branch `codex/rtx-nova-compatibility` already removed both reload commands in favour of the RTX Remix menu bar
(ADR 0361), limited unsigned probes to single-player (ADR 0360) and recorded a Nova server patch. This decision
carries that work forward and closes the surfaces the wider audit found.

## Decision

### Console commands

1. No shipped client command may match a known anti-cheat signature. The one observed match, `x_reload`, is gone with
   `poolrtx_reload` and `cfrtx_reload`; their actions are the menu items **Reload Poolrooms RTX** and
   **Reload gm_construct RTX** on the map they belong to (ADR 0361). `tools/tests/test_server_invisible.py` checks
   every shipped `concommand.Add` name against the full Nova 1.12.0 table when its public checkout is present, and
   against the observed signature always.
2. `advmat_rtx_reload` (Advanced Material Editor) stays: its file is `sv_`-realm and never registers in a client
   realm, which is the table an anti-cheat scans. Renaming it would break server admin scripts for no gain.
3. Every other client command (`rtx_*`, `nativeloader_*` status and menu commands, `mmdhl_*`, `mmdvmd_*`, `nlglass_*`,
   `nl_vr_*`, `dts_*`, `bbs_*`, `bloodoverhaul_*`) stays. They change client state only; none matches a signature.

### Debug runners

4. `nativeloader_debug_report` and `nativeloader_debug_run` are **registered only in a game the player hosts**:
   single-player or a listen server. On another player's server the client realm registers neither, so a server-side
   probe can neither list them in `concommand.GetTable()` nor run them with `ConCommand`; nothing is written under
   `data/nativeloader_debug/`. The host check is repeated when a command runs, because a realm can outlive its host
   state; then it refuses before opening a file.
5. This supersedes ADR 0336's and ADR 0360's server availability of the reports and probes. An agent can debug only a
   game the player hosts.

### Convars

6. The companion, the G1 glass add-on, VR, the load accelerator and the fixes' own remaster add-ons add no
   `FCVAR_USERINFO` client convar and no `FCVAR_REPLICATED` server convar. The third-party add-ons the package ships
   keep the shared settings their own design had (`seamless_portals_*` userinfo, `niknaks_datapackage_*`,
   `advmat_*`, `mmdhl_*` userinfo and replicated settings): a server that installs those add-ons reads them, and
   hiding them would break those features. The test checks the boundary.

### Net, catalog, prelude and guard

7. **Net:** the verified environments keep ADR 0052's scoped `net`: a channel the server has not registered is
   dropped locally and nothing is sent. An ordinary add-on's unknown channel is refused by the engine. No
   client→server control traffic exists for a server that does not run the add-on.
8. **The verified catalog stays** (ADR 0052, ADR 0336): it is what makes a remaster's sky, sun and lights work on
   servers that block client Lua. Its scripts are bound by rules 1-6; another subscribed RTX package's Lua runs under
   the same rules, and a package that registers a matching command or a remote debug runner is its author's
   responsibility.
9. **The DirectX level stays** (ADR 0246): in a multiplayer game `render.GetDXLevel()` answers the started level
   (90), which is the feature that keeps DirectX checks from rejecting RTX players. `NativeLoaderDXLevel` stays
   readable by any Lua, a server's included: hiding the answer or the override would either defeat the feature or be
   security by obscurity. `render.Supports*` and `mat_info` still show the engine's real state, as ADR 0246 says.
10. **The render guard's `hook.Call`/`hook.Add` detours, including inside DLib and ULib, stay.** They are visible only
    to code already running in the client realm; they remove no anti-cheat hook and match no anti-cheat signature;
    removing them would bring back the crashes and breakage they exist for.
11. **The engine guard and load accelerator's `gmsv_` modules stay.** They load in a server realm only in a game the
    player hosts; a remote dedicated server never loads them.

### What is not claimed

Complete invisibility from arbitrary client Lua is not achievable while the package's code runs in that realm: a
probe can enumerate `_G`, call `debug.getinfo`, read `render.GetDXLevel()`, list the add-on folders and see a
third-party add-on's userinfo convars. This decision removes what an anti-cheat rule can act on and what a server
needs, not what a determined inspector can see. The residual list is in the plan (§2.10, §4) and in the report.

## Consequences

- A server with stock Nova Defender 1.12.0 no longer reports `poolrtx_reload` or `cfrtx_reload`; the commands do not
  exist. The Nova operator patch from the earlier branch is still available but no longer needed for these names.
- Debug reports and probes are unavailable on another player's server; they work in single-player and on a listen
  host. The report's `session` data (scripts, packages, dropped channels) is therefore local-game data in practice.
- The RTX remaster still runs its Lua on servers through the verified catalog; nothing the package registers there
  matches a Nova rule or changes server state.
- `tools/tests/test_server_invisible.py` and the extended `debug_commands_harness.lua` hold the rules; the Release
  gate runs them.

## Verification

- Unit: the command-name scan (255 signatures, 299 shipped names, zero matches after the change), the convar
  boundary, the debug runner's absence on a remote realm and its presence in single-player and on a listen host, the
  refusal of a realm that outlived its host state.
- Live: a local dedicated server with stock Nova Defender 1.12.0, `sv_allowcslua 0`, and a separate client with the
  published main package (before) and this branch's package (after); a server-side probe that snapshots the client's
  commands, convars, hooks, net receivers, files, globals and DX answer; the same actions in both runs (join,
  `poolrtx_reload`, a map change, the RTX menu, `nativeloader_debug_report`); single-player checked for the sky,
  lights, companion menu and the menu reload. Evidence in `out/server-invisible/`, report
  [server-invisible-report.md](../handover/server-invisible-report.md).

## Alternatives

- **Stop running the verified catalog on servers:** would remove the whole class of exposures, but also the
  remaster's sky, sun, lights and visibility on servers (ADR 0336's feature). Not needed for the false positive.
- **Rename the debug commands instead of removing them:** a remote server could still call them, and a probe would
  still see an unsigned Lua runner; the user asked for invisibility, not a quieter name.
- **Hide the globals, the DX table and the guard's hooks:** a large refactor of every cross-file global, a rebuilt
  client module and a weaker diagnostic record, for no rule that acts on them. It would also break ADR 0246's
  documented transparency.
- **A project signature on the debug runners:** a player's own agent could no longer debug, and the commands would
  still be registered.
