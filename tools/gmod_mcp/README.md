# GMod MCP server

A [Model Context Protocol](https://modelcontextprotocol.io) server that lets an agent drive a running Garry's Mod:
start a test copy, start the user's own field game on explicit request (`allow_field=true`), or attach to an
already-running game (`gmod_attach` / `gmod_detach`), see it, play as the player, direct NPCs that react to the player,
change settings, debug with RTXDebug, and write Lua and binary add-ons while the game runs
([ADR 0402](../../docs/decisions/0402-a-gmod-mcp-server-for-agents.md),
[ADR 0795](../../docs/decisions/0795-gmod-mcp-field-game-and-attach.md)). A developer tool: it is not in the RTX
package; shipping it to players is a later decision.

## Trying it

The repository's [`.mcp.json`](../../.mcp.json) registers it as `gmod` for every Claude Code session opened in a
checkout of this repository (Claude Code asks once to approve a project server). Then ask, for example: "Start the PoC
on gm_construct, spawn a citizen that waves when I come near, walk up to it and show me a screenshot", and quit with
"quit the game". From a shell, [`session_check.py`](session_check.py.md) runs the same kind of session as a script.

It needs Windows, Python 3.10+, Pillow (window captures and scaling only), a test copy with the loader and the RTX
package installed (`tools\poc_session.py install`) for RTX, and Visual Studio 2022 Build Tools (x64) for binary
modules.

## How it works

```
Claude Code --stdio, JSON-RPC--> mcp_server.py --pipes, JSON lines--> mcp_host.py --> gmod.exe
                                      |                                  (hidden desktop)    |
                                      +-- files in the copy's garrysmod/data ----------------+
                                          gmod_mcp/in|out (Lua), rtx_debug/requests|results (RTXDebug)
```

- **No network listener** anywhere: the game is reached through its console window (`WM_COPYDATA`, what `-hijack`
  uses), files in its data folder, and RTXDebug's own request protocol.
- **One host process per game** ([`mcp_host.py`](mcp_host.py.md)), started through
  [`tools/lib/hidden_desktop.py`](../lib/hidden_desktop.py.md) so the game and its windows never reach the screen or
  take the keyboard (`visible: true` when the person wants to watch or play along). It reuses
  [`poc_session.py`](../poc_session.py.md)'s launch, crash-prompt watchdog, hang and device-loss checks and normal
  quit, and quits the game by itself when the server goes away or after 30 idle minutes.
- **The shared PoC lock** `out\r10\poc.lock` of the main checkout is taken while any game runs, with the protocol the
  other drivers use; another task's lock is never taken over.
- **What a session puts in a copy** (the bridge files in `data/gmod_mcp`, the live add-on, modules in `lua/bin`,
  screenshots) is listed in `out\gmod_mcp\ledger\<copy>.json` and removed at quit; a killed server's leftovers go at
  the copy's next start. The live add-on and screenshots are kept in the session's evidence folder,
  `out\gmod_mcp\sessions\<time>-<session>-<copy>\` of the main checkout.

## Games

- **Test copies** run directly: `poc` (the PoC) and any copies listed in the main checkout's git-ignored
  `out\gmod_mcp\copies.json`, `{"copies": {"main": "<root>", "dev": "<root>"}}` (or `GMOD_MCP_COPIES`).
- **The user's own field game** (`field`, named by Steam's `appmanifest_4000.acf` or `FIELD_ROOT`) is refused by
  default and requires explicit `allow_field: true` on `gmod_start` or `gmod_attach` (only when the user asks in the
  current conversation, [ADR 0795](../../docs/decisions/0795-gmod-mcp-field-game-and-attach.md)):
  - **Attach (`gmod_attach`)**: connects to a running `Valve001` window (e.g. started from Steam) without restarting
    it. Add `-condebug` to Steam launch options if console reading is desired; screenshots, Lua, world, player, NPC
    and RTXDebug tools work even without `-condebug`. Disconnect with `gmod_detach` (unloads bridge hooks, restores
    convars, cleans temporary files, leaves the game open).
  - **Launch (`gmod_start` with `copy: "field", allow_field: true`)**: starts the field game visibly with Workshop
    mounted, user display settings preserved, `config.cfg` backed up and untouched (no `settings_back`), `SteamAppId=4000`
    in the environment (no `steam_appid.txt` written), and no idle auto-quit.

## Routes and gates

Every change goes through a route the player has; RTXDebug's developer gate is unchanged. A refusal says which gate
refused and whether the player could open it.

| What | Single-player | A listen server this copy hosts | Another server (joined) |
|---|---|---|---|
| Server Lua (`gmod_lua` realm server, NPCs, spawning, the world view, events, the player's moves) | `lua_run` in the host's console | the same | refused: only the server's operator runs server Lua |
| Client Lua | the host's server sends a loader with `SendLua` | the same | `lua_run_cl`, which only `sv_allowcslua 1` allows |
| Menu Lua | RTXDebug `Lua.Eval`, behind its developer gate (`-insecure`, single-player, `sv_cheats 1`, as `gmod_start` starts it) | refused (gate) | refused (gate) |
| Cheat commands (`noclip`, `setpos`...) | `sv_cheats 1` at start | `sv_cheats 0` at start; the host may set it | reported as needing `sv_cheats 1`, which only the operator can set |
| Console commands, the player's keys, chat, screenshots | yes | yes | yes |
| Binary modules | yes | yes | a client module, loaded with `lua_run_cl` where `sv_allowcslua 1`; the server realm is the operator's |
| RTXDebug (read-only diagnostics; mutations behind its gate) | yes | yes (gate closed) | not loaded there (ADR 0349) |

## Privacy

- The console is read only from this session's start, never an older log.
- In single-player its lines are returned whole with SteamIDs masked; in any multiplayer game only lines of fixed
  engine and tool shapes are returned (refusals, `"name" = "value"`, map loads, the tools' markers): other players'
  chat and identities are never read.
- The event log records the local player's chat in single-player only; players are never named in any answer.
- Chat goes out like any console command, in every mode, as the player's own words; only reading is limited (the
  user's word of 2026-12-17, which removed the first version's refusals of chat in multiplayer and of modules on
  another server).

## Tools

| Tool | Does |
|---|---|
| `gmod_copies` | known installs (`poc`, `field`, configured copies), loader/RTX state, running PIDs, PoC lock holder |
| `gmod_start` | start a test copy (or `field` with `allow_field: true`) and wait for the map or menu |
| `gmod_attach`, `gmod_detach` | attach to an already-running game (`allow_field: true` for `field`); disconnect without closing the game (unloads bridges, restores convars, cleans temp files) |
| `gmod_wait`, `gmod_status`, `gmod_quit`, `gmod_map` | wait for a map, menu or console line; state and gates; quit (or detach if attached); change map, join, leave |
| `gmod_screenshot` | the game's own `jpeg` of the presented (path-traced) frame as an image; HUD hidden; an optional camera |
| `gmod_console_read`, `gmod_console` | this session's console (filtered in multiplayer); commands with refusals explained |
| `gmod_world`, `gmod_events` | the player and the nearest entities with NPC state; damage, deaths, use, arrivals, reaction rules |
| `gmod_lua` | Lua in the server, client or menu realm; values back as JSON |
| `gmod_player` | teleport, look, move, goto, press, track, give, weapon, god, noclip, health, say (on another server: move, press, say) |
| `gmod_npc` | spawn, command (goto, follow, face, attack, flee, relationship, gesture, sequence, say, sound...), react rules |
| `gmod_spawn`, `gmod_entity`, `gmod_camera` | props, ragdolls, entities, vehicles; edit or remove an entity; hold a camera |
| `gmod_convar`, `gmod_remix` | convars with restore at quit; Remix options and debug views through RTXDebug |
| `gmod_rtxdebug`, `gmod_probe` | any RTXDebug function; rtx_agent's health, frames, profile, exercise |
| `gmod_addon`, `gmod_module` | the live Lua add-on; binary modules compiled and loaded under a fresh name |

NPC reaction rules run in the game (`trigger` near, far, sees, damaged, used, chat, killed; a list of actions with
delays), so an NPC answers the player at once; the agent sees each firing in `gmod_events` and can change the rules.

## Files

| File | What |
|---|---|
| [`mcp_server.py`](mcp_server.py.md) | the stdio server: handshake, tool list, calls in worker threads, progress, cancellation |
| [`mcp_protocol.py`](mcp_protocol.py.md) | JSON-RPC framing, version negotiation, the schema validator, result shapes |
| [`mcp_tools.py`](mcp_tools.py.md) | the 25 tools: schemas, descriptions, handlers, refusals |
| [`mcp_session.py`](mcp_session.py.md) | one game seen from the server: host link, console reading and its filter, Lua routes, gates, quit; the manager and the lock |
| [`mcp_host.py`](mcp_host.py.md) | the per-game host on the hidden desktop |
| [`mcp_copies.py`](mcp_copies.py.md) | test copies, the refusal of the user's game, the lock, the ledger |
| [`mcp_lua.py`](mcp_lua.py.md) | routes, the console lines, the request wrapper |
| [`mcp_rtxdebug.py`](mcp_rtxdebug.py.md) | RTXDebug's request protocol and the gates' names |
| [`mcp_modules.py`](mcp_modules.py.md) and `module_template.cpp` | binary modules: MSVC against [`third_party/gmod`](../../third_party/gmod/README.md)'s Lua headers |
| [`bridge_sv.lua`](bridge_sv.lua.md), [`bridge_cl.lua`](bridge_cl.lua.md) | the in-game bridges (events, the player's drive, NPCs and rules, spawning; camera, HUD, bubbles) |
| [`session_check.py`](session_check.py.md) | the scripted session in a test copy |
| `tests/` | unit tests, no game needed ([`tools\test.ps1`](../test.ps1.md) runs them) |
