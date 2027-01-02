# bridge_sv.lua

The GMod MCP server's bridge in the server realm of a game a test copy hosts (single-player or a listen server).
The server writes it to the copy's `garrysmod/data/gmod_mcp/bridge_sv.txt`; [`mcp_lua.py`](mcp_lua.py.md)'s request
wrapper loads it with `RunString` when `GMODMCP` is missing (a map change resets the realm) or of another `VERSION`.
It registers **no console command and no network string**: the server calls `GMODMCP.<Function>{...}` from its own
requests and reads the answers from data files.

| Function | Does |
|---|---|
| `Hello()` | map, single-player, max players, dedicated, humans, listen host, gamemode, `sv_cheats`, `sv_allowcslua`, `boot` (bridge load `SysTime()`) |
| `World{radius, limit, classes, center}` | the local player (position, eyes, view, velocity, health, armor, weapons, noclip, god, the drive) and what they look at, then the nearest entities (map logic and clutter left out; `classes` Lua patterns instead) with model, position, health, frozen, NPC state, schedule, enemy, weapon, disposition to the player, sight, and what this bridge does with it |
| `Events{since, limit, types}` | the event log from a sequence number (`next` for the next poll; 400 kept) |
| `Player{action, ...}` | teleport, look (ang or at), move (forward/side -1..1, seconds, run, buttons, look_at), goto (walks to a point or entity: turns towards it, hops when blocked, ends `arrived`, `stuck` or `timeout`), press (buttons for seconds), track (keeps looking at a target), stop, give, weapon, strip, ammo, god, noclip, health, kill, respawn, say (single-player only) |
| `NPCSpawn{class, pos or distance, yaw, weapon, model, name, health, disposition, squad, keyvalues}` | an NPC in front of the player (on the ground, facing the player) or at `pos`, named `mcp_npc_<n>` unless named, in the player's undo list |
| `NPC{npc, action, ...}` | goto, follow, unfollow, face, attack, flee, relationship (an entity or a class), gesture (a sequence or an `ACT_` activity), sequence (scripted, then idle again), say (a chat line, a speech bubble on the host's screen, an optional sound), sound, stop, health, weapon, remove; `describe` |
| `React{npc, trigger, radius, cooldown, once, words, actions}`, `Unreact`, `Rules` | reaction rules the game runs four times a second and on its own hooks: `near` (the player comes within the radius), `far` (leaves it), `sees` (within it and visible), `damaged` (by the player), `used`, `chat` (the local player's words in single-player, optionally containing one of `words`), `killed` (an NPC dies within the radius); actions as for `NPC`, each with a `delay` |
| `Spawn{kind, model or class, pos or distance, ang, frozen, name, keyvalues}` | a prop, ragdoll, entity, weapon or spawn-list vehicle, in the player's undo list |
| `Entity{target, ...}` | position, angles, freeze, velocity, colour, material, model, health, name, ignite, extinguish, keyvalues, an input with parameter and delay, or remove |
| `ConVars(names)` | value, default, help, cheat, replicated, archive, minimum and maximum of server-side convars |
| `Unload()` | clears player drive, NPC state, rules and events, removes `gmod_mcp_tick` and every `gmod_mcp*` hook, and clears `GMODMCP` (called on `gmod_detach`) |

The local player is `Entity(1)` in single-player and the listen server's host otherwise. Entities are reported as
`{index, class, name}`; players only as `{index, class, player, me}`, never with a name or an id.

Events: `damage` (to or by the player or an NPC), `npc_killed`, `player_died`, `player_spawned`, `use` (once a second
per entity), `chat` (single-player only: on a server other players' messages are theirs and nothing records them),
`npc_created`, `npc_spawned`, `npc_said`, `npc_arrived`, `spawned`, `react`, `react_error`, `drive_done`,
`bridge_loaded`.

The player is driven through `StartCommand` and `SetupMove` (movement, buttons, view) and `SetEyeAngles`, which is
smooth in single-player; on a listen server the host's own prediction may jitter.

Tests: [`tests/test_mcp_tools.py`](tests/test_mcp_tools.py.md) compiles it (lupa) and checks names LuaJIT reserves;
[`session_check.py`](session_check.py.md) exercises it in a game.
