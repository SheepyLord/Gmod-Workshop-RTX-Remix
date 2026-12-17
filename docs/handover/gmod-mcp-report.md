# A GMod MCP server for agents, milestone 1 (2026-12-16)

Claude, a side session of the coordinating session, on the branch `claude/recursing-banach-a83809`. Decision:
[ADR 0402](../decisions/0402-a-gmod-mcp-server-for-agents.md). The tool: [tools/gmod_mcp](../../tools/gmod_mcp/README.md).
Merged into `main` on 2026-12-17 at the user's word ([below](#the-merge-2026-12-17)); nothing in `packages/` changed,
so the merge uploads nothing to the Workshop.

## What was asked

The user, 2026-12-16: "We had built a debug module for Gmod, could be upgrade it to a Gmod MCP to facilitate agent
use of the game?" The coordinating session's brief: plan with the user, then build a first milestone of a Model
Context Protocol server that lets an agent drive and inspect a running game through the debug module and the tools
that exist, with no network listener, the mutation gate as it is, test copies, never other people's chat or SteamIDs,
no loader change.

While the design was being read the user added: "to expand the MPC, I want it to allow agent to actually control /
play the game. For example, implementation could include controlling the NPCs to react to player, adjust the game
setting and debugging, making lua / binary addon in real time."

Their answers to the design questions (asked with the choices and a recommendation each):

| Question | Answer |
|---|---|
| Which installs may it drive? | "Test copies only, which we later ship with the RTX package" |
| Where may the agent change the game? | "Both single and multiplayer, if a command can not be ran with sv_cheats 0 and user has no access to change it to sv_cheats 1, report it." |
| How built and registered? | Standard library, a project `.mcp.json` (the recommendation) |
| The first milestone | "Everything at once" (binary modules built live included) |

So the brief's "on other people's servers stay read-only" became: what the player could do, with what the player
cannot open reported. The first version added two refusals of its own, chat in multiplayer and binary modules on
another server; on 2026-12-17, with the merge, the user removed both: "Remove the two refusals you added yourself,
since they might cause unintended behavior" ([below](#the-users-changes-of-2026-12-17)).

## What was built

- **The server** (`mcp_server.py`, `mcp_protocol.py`): MCP over stdio, JSON-RPC 2.0 one message a line, protocol
  versions 2024-11-05 to 2025-11-25, tools only, progress notifications, cancellation, calls in worker threads.
- **One host per game** (`mcp_host.py`) started through `tools/lib/hidden_desktop.py --require --desktop gmod-mcp`:
  the game and its windows on a desktop that is never shown; `poc_session.py`'s launch, crash-prompt watchdog, hang
  and device-loss checks, settings back for Steam Cloud and normal quit reused as they are. The host quits its game
  when the server's pipe closes, after 30 idle minutes, or after a failure (Remix's 60 s exit grace, then the game
  ended); it writes `record.json` and keeps the session's logs.
- **Sessions** (`mcp_session.py`): modes (single-player, listen host, client, menu), the console read from the
  session's start with the privacy filter, Lua by route, the gates, the shared PoC lock (taken at the first game,
  released when none runs; another task's lock never taken), the ledger of what a session put in a copy, reaped when
  a game ends by itself.
- **Lua** (`mcp_lua.py`): routes by mode and realm (table in the README and ADR 0402), request files with a wrapper
  that returns values as JSON, console lines without `;` or `//`, results bound to a request id and a session token.
- **Bridges** (`bridge_sv.lua`, `bridge_cl.lua`): loaded from the copy's data folder by the requests that need them
  in hosted games; no console command, no network string. World view, event log, the player's drive (move, goto with
  arrival or stuck, press, track), NPC commands and reaction rules run by the game, spawning, entity edits, convars;
  camera, HUD, speech bubbles on the client.
- **RTXDebug** (`mcp_rtxdebug.py`): the module's request protocol through the host; gates named on refusal.
- **Binary modules** (`mcp_modules.py`, `module_template.cpp`): MSVC (VsDevEnv) against the vendored Lua headers
  `third_party/gmod/include`, `/MT`, a new `gm{cl,sv}_<name>_b<n>_win64.dll` per build, required in its realm.
- **23 tools** (`mcp_tools.py`), listed in the README. The project's `.mcp.json` registers the server as `gmod`.

## How it was checked

**Unit tests** (`tools/gmod_mcp/tests`, 102 cases, no game; the gate runs them): framing and the schema validator; the
server loop with stand-in tools (concurrency, cancellation, errors); the Lua wrapper run in LuaJIT (lupa) against
stand-ins for GMod's functions; the route matrix; launch arguments; the console filter against chat and SteamIDs; the
host link against a stand-in host; the file channel against a stand-in game; the lock and the ledger; RTXDebug's
request cycle; the tools' refusals in multiplayer and the player's keys there; the template compiled with MSVC
(skipped where no compiler).

**In the PoC** (x86-64 build, loader 1.1.0, gm_construct then gm_flatgrass; the RTX package
`0.0.0-dev.20261207qi3`, which the PoC's `config.json` names: the deployment still held another session's
`0.0.0-dev.20261216props1` from its last run, and the first start deployed the config's package, generation 96, as
any start does) with [`session_check.py`](../../tools/gmod_mcp/session_check.py.md), each run under the
lock, on the hidden desktop, ending with a normal quit, `settings_back: restored` and the copy clean (no
`data/gmod_mcp`, no `addons/gmod_mcp_live`, no module in `lua/bin`, no screenshot left, `rtx_debug` folders empty,
the lock gone). Evidence: `out\gmod_mcp\check*` of this worktree and the sessions under the main checkout's
`out\gmod_mcp\sessions`.

| Run | Game | Steps | Result |
|---|---|---|---|
| check1 | single-player, RTX | 26 | 25 passed: the menu realm's Lua worked, but its answer came in RTXDebug's shape (`result.value`); every route now answers in one shape |
| check2-sp | single-player, RTX | 30 | all passed |
| check3-listen | listen server this copy hosts (`players 2`), RTX | 31 | all passed |
| check4-nortx | single-player without RTX (`-nonativeloader`), basic | 10 | all passed |
| check5-sp | single-player, RTX | 34 | 33 passed: GMod's own Lua refresh did not rerun a changed file (below); the tool now reruns it |
| check6-nortx-all | single-player without RTX, all steps | 35 | all passed (its start waited about five minutes for the lock: another session's performance round; the lock race below) |
| check7-sp | single-player, RTX, the final code | 35 | all passed; the lock held from the start to the quit |
| check8-join | the PoC as a listen server, the x86-64 test copy joining | 2 | its client gave up waiting for the lock (finding 3) |
| check9-join | the same, after the fix | 25 | all passed: the PoC hosted (RTX), the x86-64 copy (same game version, without RTX) joined on this machine's network address |
| check10-join | the same, after the user's changes of 2026-12-17 (the RTX package published that day on the PoC) | 30 | 29 passed: the joined copy's chat reached the host's `PlayerSay` and its client module loaded through `lua_run_cl`; a second chat line sent 0.1 s after the first never arrived ([below](#the-users-changes-of-2026-12-17)) |
| check11-join | the same, with the tool pacing chat | 31 | all passed: the host heard three lines in order, two from `gmod_player say` back to back and one from the console a second later |

What the runs showed:

- A start to a loaded map with the bridge in 17-38 s (RTX 25-38 s); a map change 12-22 s; a quit 6.5-8.7 s; a Lua
  round trip about 0.1 s; a screenshot about 1.2 s; a binary module compiled in 0.5-3 s and required in 0.1 s.
- Screenshots are the path-traced frame (the game's own `jpeg`), and without RTX the raster frame: the game's capture
  works on the hidden desktop where a window capture of a game without RTX is black.
- The NPC spawned in front of the player faced it, greeted it in chat and in a speech bubble over its head through a
  `near` rule as the player walked up (`goto` ended `arrived`), then followed; the event log had `npc_spawned`,
  `react`, `npc_said` and `drive_done`; a gesture name the model lacks came back as a `react_error` event.
- The server realm ran a module's native functions (`mcpcheck.Hello('agent')` gave "hello, agent, from mcpcheck build
  1", `Sum(1, 2, 3.5)` 6.5); a client-realm module loaded too.
- Client Lua still ran with `sv_allowcslua 0` (the host's `SendLua`), so the hosted-game route does not depend on it.
- The live add-on's autorun file ran again at the next map's start; `sv_gravity` went back at quit.
- On the listen server: the developer gate closed (`can_mutate` false), menu Lua refused naming it, chat refused (the
  first version's refusal), the
  console read gave 17 lines of fixed shapes and withheld 1,210.
- On the joined copy (`client` mode): `r_drawothermodels 2` came back as needing `sv_cheats 1` with
  `you_can_change_it` false ("only this server's operator can set sv_cheats 1: reported, not done"); `sv_cheats` and
  server Lua were refused as the operator's; client Lua ran through `lua_run_cl` (the host had `sv_allowcslua 1`);
  the player's keys moved it; teleporting and an NPC were refused, chat and a module too (the first version's
  refusals); the screenshot (raster, HUD on)
  worked; the console read gave 5 lines and withheld 124; the host's world view counted 2 humans and listed the other
  as `{index 2, class player, player, me false}`, no name.

## Findings along the way

1. **GMod's own Lua refresh did not rerun a changed add-on file** within 4 s, with RTX (check5) or without (check6,
   `-nonativeloader`, so not the load accelerator's file hooks); no refresh line in the console. `gmod_addon write` now
   reruns a file in every realm it already ran in, and an autorun file in its realm at once, so live editing does not
   depend on it. Why GMod's refresh stays quiet was not looked into.
2. **A lock race in this tool, found by its own run and fixed**: in check6 the server waited five minutes for the
   lock while another session's performance round held it, and its reaper thread, blocked behind the manager's lock
   for those minutes, ran the moment the wait ended and released the PoC lock before the session's host existed (a
   session counted as idle until then). The game then ran about a minute without the lock. Since then the wait for
   the lock holds no other lock, a session counts as active from its creation until it has ended, and a unit test
   holds it on a scratch lock path; check7 kept the lock to its quit.
3. **A start that outlived its client, found by check8 and fixed**: the two-copy check's client gave up after its
   own 900 s while the server still waited up to 1,800 s for the lock another session held; the server, its input
   closed, kept that wait going in a worker thread and would have started a game for nobody had the lock come
   free. It was stopped by hand before it did. Now the wait for the lock ends when the server is ending or the
   call is cancelled, an ending server refuses new games, and the check's client waits longer than the server.
4. **The Model Hotloader's notice in a start without the loader** ("its binary module is not installed, broken or
   modified", check4's screenshot) came from the PoC's package, `0.0.0-dev.20261207qi3`, from before
   [ADR 0395](../decisions/0395-without-rtx-the-whole-package-stands-down.md); since ADR 0395 the Hotloader stands down
   in every start without RTX. The user, 2026-12-17: "User should be able to use hotloader models without loader.
   Some user had reported issue where they subscribed the hotloader but when RTX off, the hotloader module is gone."
   Relayed to the session on the Hotloader's notice; not this change's.
5. **A vanilla client joining a listen server hosted with the RTX package** showed the Model Hotloader's notice as a
   raw key, `mmdhl.install.notice_binary` (check9's joined screenshot): the host's server sends the add-on's client
   Lua, and the client has none of its language files. Seen with the PoC's package of 2026-12-07; not checked against
   the current package.
6. Seen in the session's own console, not investigated: nine `Unknown command` lines at each RTX start
   (`r_forcehwskin`, `r_hwskin_force_flag`, `r_eyes_hwskin`, `mat_normalmap`, `mat_parallaxmap`, `cl_brushfastpath`,
   `cl_tlucfastpath`, `cl_modelfastpath`, `mat_displacementmap`), and "[gmRTX - Hardware Skinning] Timed out restoring
   r_forcehwskin before model reload".

## The user's changes of 2026-12-17

With the merge the user wrote: "Remove the two refusals you added yourself, since they might cause unintended
behavior". Removed:

- **Chat in multiplayer.** `gmod_console` sends `say ...` like any other command. `gmod_player say` goes through the
  server bridge in a game this copy hosts (`Player:Say`, no longer refused outside single-player), and on another
  server it is a console `say "<text>"` (one line of at most 200 characters, `"` and `;` replaced).
- **Binary modules on another server.** `gmod_module` builds a client module there (`realm` client by default in that
  mode) and loads it through `lua_run_cl` where that server allows client Lua. A server module is refused there,
  since the server realm is the operator's, and a build before a map is refused, since no Lua is there to load it.

Reading is unchanged: in multiplayer the console reads still withhold other players' chat and identities, and the
event log and the `chat` reaction trigger record the local player's chat in single-player only. 104 unit tests
(chat made one console line; chat on another server and through the bridge; a client module built on another server
with a stand-in compiler).

In the PoC, with the RTX package published on 2026-12-17 (`0.0.0-dev.20261217040340+6828d275`, which another session
had deployed there for its own check), check10-join, the x86-64 copy joining the PoC's listen server, passed 29 of 30
steps. The host's own `say` went through its bridge; the joined copy's `gmod_player say` reached the host's
`PlayerSay` as typed, without the quotes; its client module built in 0.4 s and loaded through `lua_run_cl` with
`Build`, `Hello` and `Sum`; a server module was refused as the operator's. The one failure: a console `say` sent
0.1 s after the player tool's line never reached the host, which fits the Source SDK's talk interval (its `say` skips
a player's line within 0.66 s of their last). So `gmod_player say` now spaces a session's lines 0.7 s apart, and
`gmod_console`'s description says the server drops a line sent too soon. check11-join with that: all 31 steps passed,
the host heard the three lines in order, and both copies were left clean.

## Not done, and limits

- **Joining another server** was checked against a listen server of this machine only (check9), not a dedicated
  server or someone else's.
- **`visible`** was not used in a game (the person's screen stays theirs); it starts the host without the launcher.
- **The main-branch copies** were not driven: list them in the main checkout's `out\gmod_mcp\copies.json`.
- No navigation-mesh paths: `goto` walks straight and hops; NPCs use the engine's own pathing.
- `gmod_start` waits up to 300 s by default; a client with a shorter tool timeout passes `wait_seconds` and then
  calls `gmod_wait`.
- Shipping to players (ADR 0402's open question): a Python on their machine, their own game instead of test copies.

## Trying it

In Claude Code opened in a checkout of this branch, approve the project server `gmod` once, then for example: "List
the GMod test copies", "Start the PoC on gm_construct and show me a screenshot", "Spawn a citizen in front of me who
waves and says hello when I come near, walk up to it and show me", "Write a server Lua file that prints every damage
event and run it", "Build a binary module with a function that returns the frame time", "Quit the game". From a
shell: `python tools\gmod_mcp\session_check.py` (add `--players 2` or `--rtx off`).

## The merge (2026-12-17)

- The user answered this session's "Merge the GMod MCP branch into main?" with "Merge it". The branch's five commits
  went onto `origin/main` squashed into one, followed by this record and by the paced chat with the checks after the
  user's changes; the ADR became 0402, since the props round had taken 0401 on `main` the day before. The shared documents merged additively: `CHANGELOG.md`, `docs/ROADMAP.md`
  and `docs/handover/README.md` with this entry first, `docs/decisions/README.md` and `docs/RESEARCH.md` after the
  props round's; `AGENTS.md` names the milestone and this report.
- New: `tools/gmod_mcp/` (with `tests/`), the repository's `.mcp.json`, ADR 0402, this report. Nothing in
  `packages/`, the loader, the runtime or the debug module.
- `tools\test.ps1 -Config Release` passed on the branch's commit `3a3d578b` ("All checks passed": the conventions,
  the C++ build and its 64 tests, every Python test folder, `tools\gmod_mcp`'s and `tools`' 2,916 among them), run
  from the short worktree `out\worktrees\gmcp` of the main checkout (a `.claude` worktree's long path breaks some
  C++ tests), and ran there again on the merged commit before the push.
