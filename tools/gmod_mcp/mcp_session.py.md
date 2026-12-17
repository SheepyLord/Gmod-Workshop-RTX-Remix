# mcp_session.py

One game of the GMod MCP server, seen from the server, and the manager of all of them.

## Session

- `start()`: removes what a killed server left in the copy (the [ledger](mcp_copies.py.md)), writes the bridges to
  `garrysmod/data/gmod_mcp/bridge_sv.txt` and `bridge_cl.txt`, makes the live add-on `garrysmod/addons/gmod_mcp_live`
  (before the launch, so the game mounts it; refused when a folder of that name is not this tool's), writes
  `host-config.json` into the session's evidence folder and starts [`mcp_host.py`](mcp_host.py.md): through
  `tools/lib/hidden_desktop.py --require --desktop gmod-mcp` unless `visible`. Waits up to 60 s for its `launched`.
- `arguments(options)`: the game's command line. Always `-game garrysmod -multirun -console -condebug -windowed`;
  `-noworkshop` unless `workshop`; add-ons on unless `addons` is false (the RTX package needs them);
  `-nonativeloader` for `rtx: false`; `-insecure` by default except when joining a server (an insecure client cannot
  join a secure one); `+maxplayers`, `+sv_lan` for a listen server, `+sv_cheats` (1 in single-player by default, 0 for
  a listen server), `+map` unless the map waits for the Workshop mount or a server is joined. `extra` takes plain
  words and `+`/`-` options only.
- `lua(realm, code)`: the route [`mcp_lua.route_for`](mcp_lua.py.md) allows for the mode; the request file
  `data/gmod_mcp/in/<id>.txt`, the console line through the host, the result `data/gmod_mcp/out/<id>.json` checked
  for the request's id and this session's token, both files removed. The menu realm goes to RTXDebug `Lua.Eval`;
  every route answers `{ok, values, value, route, realm}` or `{ok: false, error | refused}`.
- `call(realm, Function, argument)`: `GMODMCP.<Function>(argument)` in a realm's bridge, the argument as JSON,
  the bridge loaded first when missing (a map change resets every realm).
- `gates()`: what the session can do and why (host console, server, client and menu Lua, RTXDebug's developer gate
  from `Status`, `sv_cheats`, `sv_allowcslua`, whether the player can enable cheats).
- `wait_for`, `wait_quiet`, `wait_menu` (poc_session's Workshop-mount rule), `maps_loaded`, `current_map`.
- `quit()`: the convars this session changed go back, then the host's quit (settings back for Steam Cloud, console
  `quit`, helpers ended, logs kept), then `cleanup()` removes what the session put in the copy (the live add-on and
  screenshots kept in `<evidence>\kept`).

## Console reading and privacy

The game's `console.log` is moved into the evidence by the host before the launch, so the session's log starts
empty. `filter_lines(text, strict)`: in single-player every line, SteamIDs masked (`STEAM_x:y:z`, `[U:1:n]`, 17-digit
ids); in any other mode only lines of fixed shapes (`STRICT_SHAPES`: the engine's refusals, `"name" = "value"`,
`Map:`, `Clientside Lua startup!`, the Workshop mount line, `Connected to`, RTXDebug's and rtx_agent's markers,
`[ERROR] gmod_mcp...`), the rest counted as withheld. `refusals_in(text)` finds unknown commands, cheat commands,
replicated variables and blocked commands.

## Manager

Holds the sessions (`create` refuses a new one once the server is ending, and its wait for the lock ends when the
server is ending or the call is cancelled, so no game starts for a client that has gone), takes the shared PoC lock
for the first game and keeps it while any session is active (from its
creation, before its host exists, until its game has ended; the wait for the lock never blocks other calls), refuses
a second game of the same copy, and every 5 s reaps sessions whose game ended by itself (idle, crash): the host is told to
leave and the copy is cleaned. `shutdown()` closes every host's input and waits up to 120 s.

Usage: imported only. Tests: [`tests/test_mcp_session.py`](tests/test_mcp_session.py.md).
