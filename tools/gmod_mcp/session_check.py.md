# session_check.py

The GMod MCP server's check in a game: it starts [`mcp_server.py`](mcp_server.py.md) the way Claude Code does
(stdio, JSON-RPC) and, as an MCP client, plays a scripted session in a test copy under the shared PoC lock. Not run
by `tools\test.ps1` (it needs the game, the GPU and the lock); run it after a change to the server or the bridges.

## Usage

```powershell
python tools\gmod_mcp\session_check.py                       # the PoC, gm_construct, single-player, RTX on
python tools\gmod_mcp\session_check.py --players 2           # a listen server this copy hosts
python tools\gmod_mcp\session_check.py --rtx off --steps basic
python tools\gmod_mcp\session_check.py --copy main --map gm_flatgrass --evidence out\gmod_mcp\checks\main
python tools\gmod_mcp\session_check.py --players 2 --steps basic --client-copy x64   # a second copy joins
```

| Option | Meaning |
|---|---|
| `--copy` | a copy from `gmod_copies` (default `poc`) |
| `--map`, `--second-map` | the first map (gm_construct) and the one the session changes to (gm_flatgrass) |
| `--players` | 1 (single-player, default) or more (a listen server) |
| `--rtx on\|off` | `off` starts the game without the loader (`-nonativeloader`) |
| `--steps all\|basic` | `basic`: start, status, screenshot, world, Lua in the three realms, RTXDebug's status, quit |
| `--evidence` | where the answers go (default `out\gmod_mcp\checks\<UTC time>` of the checkout) |
| `--client-copy` | a second test copy of the same game version (in `copies.json`) that joins this copy's listen server without RTX, on this machine's network address (a listen server does not answer on 127.0.0.1); needs `--players 2` or more |
| `--port` | the listen server's port with `--client-copy` (27037) |

## Steps

start (waits up to 600 s for the lock, 600 s for the map), status (mode and developer gate as the mode expects),
screenshot, world, Lua in the server and client realms, Lua in the menu realm (single-player with RTX) or its refusal
naming the developer gate, RTXDebug `Status` (`can_mutate` true only in single-player; absent without RTX); with
`all`: the player walks, an NPC is spawned in front of the player with a `near` reaction rule (face, say, a voice
line), the player walks to it, a screenshot with the HUD shows the chat line and the speech bubble, the event log has
`react`, `npc_said` and `drive_done`, the NPC follows, a live Lua file is written and run, an autorun file is written,
a server and a client binary module are built and loaded and the server one called, `sv_gravity` is changed (and put
back at quit), an unknown console command is reported as one, chat goes out (listen server), a camera shot, the
console read (withheld lines only in multiplayer), a map change after which the autorun file has run and the world
view shows the new map; then quit: a normal quit and nothing left in the copy. With `--client-copy`, before the host quits: the second
copy joins (`client` mode), cheat commands are reported as needing `sv_cheats 1` that the player cannot set,
`sv_cheats` and server Lua are refused as the server operator's, client Lua runs (`lua_run_cl`) or is refused naming
`sv_allowcslua`, the player's keys move it, the host says something through its bridge, the joined copy's chat (the
player tool's `say` twice at once, paced by the tool, and a console `say` a second later) reaches the host's
`PlayerSay` in order, a client binary module is built and loaded (or its load refused naming `sv_allowcslua`), a server
module, teleporting and an NPC are refused, a screenshot works, the console read withholds lines, and the host's world view counts two players without naming them.

## Output and exit codes

`<evidence>\report.json` (each step's tool, `ok`, `seconds`, the answer or its file), one JSON file and the images of
each step, and the server's log. The session's own evidence (host log, console log, record, modules, kept add-on)
is under the main checkout's `out\gmod_mcp\sessions\`. Exit 0 when every step passed, 1 otherwise.

## Side effects

As a PoC session: the game runs on the hidden desktop `gmod-mcp`; the copy's `console.log` is moved into the session's
evidence; the field game's settings go back into Steam Cloud's `config.cfg` at quit; what the session put in the copy
is removed.
