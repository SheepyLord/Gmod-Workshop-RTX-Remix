# 0402. A GMod MCP server for agents

- **Status** Accepted 2026-12-17: merged into `main` at the user's word ("Merge it"), with the first version's two
  refusals removed as they asked the same day. Decided by the user's answers of 2026-12-16 (below).
- **Scope** A developer tool: [`tools/gmod_mcp`](../../tools/gmod_mcp/README.md) and the repository's
  [`.mcp.json`](../../.mcp.json). No change to the RTX package, the loader, the runtime or the debug module; nothing
  in `packages/`, so a merge publishes nothing to the Workshop.
- **Report** [gmod-mcp-report.md](../handover/gmod-mcp-report.md).

## Context

The user, 2026-12-16: "We had built a debug module for Gmod, could be upgrade it to a Gmod MCP to facilitate agent
use of the game?", and while the design was being read: "to expand the MPC, I want it to allow agent to actually
control / play the game. For example, implementation could include controlling the NPCs to react to player, adjust
the game setting and debugging, making lua / binary addon in real time."

What existed: RTXDebug 0.2.2 (`packages/fixes/licenses/rtxdebug/checkout`), a gated Lua API with an external request
protocol through files and a console command, no network listener; its developer gate (local single-player,
`-insecure`, `sv_cheats 1`, decided natively, [ADR 0237](0237-developers-set-remix-options-through-the-debug-modules-developer-gate.md))
opens `Lua.Eval` in any realm, memory and detours. The `rtx_agent` add-on's probes. The companion's debug reports and
probes, in a game the player hosts only ([ADR 0343](0343-the-rtx-package-is-server-invisible.md)); RTXDebug is not
run on another player's server ([ADR 0349](0349-optional-rtx-debug-transport-stays-off-other-servers.md)).
`tools/poc_session.py` launches, watches and quits test games with nobody at the keyboard.

Asked with the choices laid out, the user answered:

- Games: "Test copies only, which we later ship with the RTX package".
- Where the agent may change the game: "Both single and multiplayer, if a command can not be ran with sv_cheats 0 and
  user has no access to change it to sv_cheats 1, report it."
- Setup: Python's standard library and a project `.mcp.json` (the recommended choice).
- The first milestone: "Everything at once", binary modules built while the game runs included.

## Decision

1. **A Model Context Protocol server over stdio** in `tools/gmod_mcp`, Python's standard library only (Pillow for
   window captures and scaling), registered as `gmod` in the repository's `.mcp.json`. **No network listener**
   anywhere: the game is reached through its console window (`WM_COPYDATA`), files in its data folder and RTXDebug's
   request protocol.
2. **One host process per game**, started through `tools/lib/hidden_desktop.py`: the game and its windows stay on a
   desktop that is never shown (`visible` on request, for a person who wants to watch or play), and the host reuses
   `poc_session.py`'s launch, crash-prompt watchdog, hang and device-loss checks, settings back for Steam Cloud and
   normal quit. A host quits its game when the server goes away or after 30 idle minutes. The shared lock
   `out\r10\poc.lock` is held while any game runs; another task's lock is never taken over.
3. **Test copies only in milestone 1**: the PoC and the copies a person lists in the main checkout's git-ignored
   `out\gmod_mcp\copies.json`. A folder Steam's `appmanifest_4000.acf` names is the user's own game and is refused.
   Shipping the server with the RTX package, and so driving players' own games, is a later decision.
4. **Every change takes a route the player has; RTXDebug's developer gate is unchanged.** Server Lua runs through
   `lua_run` in the host's console in a game the copy hosts (single-player or a listen server); client Lua through a
   short `SendLua` loader from that host's server, or `lua_run_cl` on another server, where only `sv_allowcslua 1`
   allows it; menu Lua only through RTXDebug's `Lua.Eval` behind its developer gate (a single-player start has
   `-insecure` and `sv_cheats 1`). Code and results travel as files (`data/gmod_mcp/in`, `out`), bound to a request id
   and a session token.
5. **Multiplayer as the user chose**: the agent does what the player could do; a refused command is reported with the
   gate (`sv_cheats`, the server's operator, a blocked command) and whether the player could open it (they host the
   game) or not (another server). The server adds no refusal of its own: chat goes out in every mode as the player's
   words, and on another server a client binary module loads where that server allows client Lua. (The first version
   refused both, chat in multiplayer and modules on another server; the user removed the two on 2026-12-17: "Remove
   the two refusals you added yourself, since they might cause unintended behavior".)
6. **Privacy**: the console is read from the session's own start only. In single-player its lines are returned whole
   with SteamIDs masked; in any multiplayer game only lines of fixed engine and tool shapes, the rest counted as
   withheld: other players' chat and identities are never read. Players are never named in an answer; the event log
   records the local player's chat in single-player only.
7. **In-game bridges** (`bridge_sv.lua`, `bridge_cl.lua`) are written to the copy's data folder and loaded by the
   requests that need them, in games the copy hosts; they register no console command and no network string. They
   drive the player (`StartCommand`, `SetupMove`), command NPCs and run **reaction rules in the game** (near, far,
   sees, damaged, used, chat, killed, each a list of actions with delays), so an NPC answers the player at once and
   the agent sees each firing in the event log.
8. **Live add-ons**: a session's Lua add-on folder `garrysmod/addons/gmod_mcp_live` is made before the launch so the
   game mounts it; GMod's Lua refresh reruns a changed file. Binary modules are compiled with MSVC against the Lua
   headers vendored in `third_party/gmod` into `gmcl_`/`gmsv_<name>_b<n>_win64.dll`, a new name per build because a
   loaded module stays loaded, and required in their realm. Everything a session puts in a copy is listed in a
   ledger and removed at quit, or at the copy's next start after a killed server.

## Why this does not reopen what earlier decisions closed

- **ADR 0237**: the developer gate's code and inputs are unchanged, and the menu realm, memory, detours and Remix
  options outside RemixConfig's list still need it. The host-console route is what the host of a game always has
  (`lua_run` in their own console); the server opens nothing for anyone else.
- **ADRs 0336, 0343, 0349**: the RTX package is unchanged and registers nothing new. On another server the server
  sends only console text the player could type, chat included; it loads no bridge there, and a request the player
  asks for (Lua, which leaves no global, or a client module the agent built) runs only where that server allows
  client Lua; an anti-cheat add-on there may see a module loaded that way (ADR 0343).
- **Rule 4, ADR 0003**: the loader's allowlist is about packages and is untouched; a module the agent builds lives
  in a test copy's `lua/bin` for its session and never reaches a package or the loader.

## Consequences

- An agent in this repository can start a test copy, see the path-traced frame, read the session's console, play as
  the player, spawn and direct NPCs with rules that react to the player, change convars and Remix options with
  restore, run Lua in three realms and write Lua and binary add-ons while the game runs; 23 tools.
- Checked in the PoC under the lock by `tools/gmod_mcp/session_check.py` in single-player, as a listen-server host,
  without RTX, and with a second test copy joining the PoC's listen server ([report](../handover/gmod-mcp-report.md)).
- A test copy's `console.log` is moved into the session's evidence at each start, as a PoC run does; the field game's
  settings go back into Steam Cloud's `config.cfg` at each quit.
- Open for later decisions: shipping to players (a Python for players, their own game instead of test copies),
  watching or playing along in a visible window as a habit, navigation-mesh paths for the player and NPCs, the
  field game on request.

## Alternatives

- **RTXDebug's `Lua.Eval` only** (behind its gate): single-player alone; the user chose multiplayer too.
- **A listener in the game** (socket, HTTP): the debug module avoids one by design, and anti-cheat add-ons look for one.
- **Real input** (SendInput, computer use): cannot reach a hidden desktop, takes the person's keyboard, and the
  computer-use tool cannot target GMod; console commands and server-side movement drive the player instead.
- **The agent polling and steering NPCs alone**: a round trip per reaction; rules in the game answer at once.
- **The official MCP SDK**: less protocol code, but a dependency in every checkout and in CI; the user chose the
  standard library.
