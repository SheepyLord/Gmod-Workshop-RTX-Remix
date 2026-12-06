# 0344. Debug commands follow the host and server resets stay local

- Status: Accepted 2026-12-05 for the user's request to keep RTX and the enhancement packages active while reducing
  signals that reach other players' servers and their Lua probes.
- Corrects [ADR 0343](0343-the-rtx-package-is-server-invisible.md)'s implementation of host-only debug commands:
  initial registration alone is insufficient when the local player appears late or a client realm outlives its host.
- Amends the classic-defaults command behavior in [ADR 0020](0020-classic-rtx-settings-as-defaults.md).
- Package only: the companion's client Lua. No loader or native module change is needed for these two routes.

## Context

The prior branch removed the two reload-command false positives and registered `nativeloader_debug_run` and
`nativeloader_debug_report` only when the client script first saw a single-player game or a listen host. A listen
server can load that script before `LocalPlayer()` is valid, leaving its host without either command. Conversely,
if the client realm persists after leaving a listen host, the registrations stay in `concommand.GetTable()` even
though the callbacks refuse to run. A server-sent client Lua probe can see that table.

The companion's `nativeloader_rtx_defaults` command also called `nativeloader_rtx_defaults_server` after changing
local defaults, without checking whether the player hosted the server. The reset's server half belongs to a local
game; sending its name to another player's server is avoidable.

## Decision

1. Keep the debug callbacks private until the client is a single-player game or a valid listen host. Check host
   status when the script loads and on a quarter-second timer. Register both commands together only then. Only a
   host gains `ShutDown` and `InitPostEntity` lifecycle hooks; a remote client gains neither. Remove both commands
   and those hooks when host status is lost. Remove the commands at `ShutDown` and recheck at the next hosted
   `InitPostEntity`. A saved callback still checks host status before it opens a file.
2. `nativeloader_rtx_defaults` resets the client's settings anywhere RTX runs. It sends the server reset command
   only in single-player or from the listen host. A remote player receives no companion server reset traffic from
   that action.
3. Keep the verified RTX Lua catalog, the sky, render guard, DX-level answer and all enhancement packages running
   in remote multiplayer. These changes remove two unnecessary control routes; they do not conceal the active RTX
   renderer, mounted files, subscribed item or every add-on convar from arbitrary client Lua.

## Consequences and verification

A listen host gains the debug commands once its player exists, including after a map change. A client that leaves
that host has no debug command registration in a later remote realm; a saved callback cannot run a probe. Remote
players still get the local classic-settings reset without requesting a server reset. The host keeps both halves.

The LuaJIT harnesses cover remote, late listen-host, lost-host, shutdown/re-entry, single-player and the classic
defaults command in all three realms. The Release gate and PoC/dedicated-server sessions are recorded in the
[server-invisible report](../handover/server-invisible-report.md). Residual server and client-probe signals are
listed in the [revised survey](../handover/server-invisible-plan.md); a Nova result alone is not universal proof.
The dedicated `sv_allowcslua 0` probe measured nine project-specific userinfo keys still reaching the server;
these belong to server-backed enhancement tools and this decision does not silently remove their settings.
