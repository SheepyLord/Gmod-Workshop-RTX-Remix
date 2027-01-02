# mcp_session.py

One game of the GMod MCP server, seen from the server, and the manager of all of them.

## Session

- `start()`: removes what a killed server left in the copy (the [ledger](mcp_copies.py.md)), writes the bridges to
  `garrysmod/data/gmod_mcp/bridge_sv.txt` and `bridge_cl.txt`, makes the live add-on `garrysmod/addons/gmod_mcp_live`
  (before the launch, so the game mounts it; refused when a folder of that name is not this tool's), writes
  `host-config.json` into the session's evidence folder and starts [`mcp_host.py`](mcp_host.py.md): through
  `tools/lib/hidden_desktop.py --require --desktop gmod-mcp` unless `visible`. For the field install (`is_field`),
  anchors `log_origin` at the current end of `console.log`, sets `settings_back=false`, sets `detach_on_eof=true` and
  `watch_health=false` for visible runs, and disables idle auto-quit when `idle_minutes` is 0.
- `attach(pid, mode_hint=None)`: attaches to an already-running `Valve001` process without restarting it, anchors
  `log_origin` at the current end of `console.log`, detects `-condebug` from the process command line (and flips
  `condebug=true` if `console.log` grows), writes only `data/gmod_mcp` bridges (never creates
  `addons/gmod_mcp_live`), launches `mcp_host.py` on the visible desktop with `attach_pid`, and probes live mode and map
  via `probe_mode()`.
- `arguments(options)`: the game's command line. Always `-game garrysmod -multirun -console -condebug`; adds
  `-windowed -w <w> -h <h>` unless `keep_display` (default for visible field starts without explicit dimensions);
  `-noworkshop` unless `workshop`; `-nonativeloader` for `rtx: false`; `-insecure` by default for test copies unless
  joining a server (false by default for field); `+maxplayers`, `+sv_lan` for a listen server, `+sv_cheats` (unset by
  default for field unless `cheats` is specified), `+map` unless Workshop mount or server join. `extra` takes plain
  words and `+`/`-` options only.
- `lua(realm, code)`: the route [`mcp_lua.route_for`](mcp_lua.py.md) allows for the mode; the request file
  `data/gmod_mcp/in/<id>.txt`, the console line through the host, the result `data/gmod_mcp/out/<id>.json` checked
  for the request's id and this session's token, both files removed. The menu realm goes to RTXDebug `Lua.Eval`;
  every route answers `{ok, values, value, route, realm}` or `{ok: false, error | refused}`.
- `call(realm, Function, argument)`: `GMODMCP.<Function>(argument)` in a realm's bridge, the argument as JSON,
  the bridge loaded first when missing (a map change resets every realm).
- `gates()`: what the session can do and why (host console, server, client and menu Lua, RTXDebug's developer gate
  from `Status`, `sv_cheats`, `sv_allowcslua`, whether the player can enable cheats).
- `wait_for`, `wait_quiet`, `wait_menu` (poc_session's Workshop-mount rule), `wait_map_bridge` (bridge `boot` polling
  when `-condebug` is absent), `maps_loaded`, `current_map` (console log with bridge fallback).
- `detach()`: calls `GMODMCP.Unload()` in client and server bridges (removing hooks, timers, held camera and HUD
  overrides), restores session-changed convars, tells the host to `detach` without closing the game, and cleans
  non-locked ledger entries while leaving loaded DLLs/mounted live add-ons listed until the game exits.
- `quit()`: on an attached session delegates to `detach()`; on a launched session restores convars, tells the host to
  quit (`settings_back=false` for field), and cleans up the ledger.

## Console reading and privacy

On test copies the host moves old `console.log` into evidence before launch (`log_origin = 0`). On field starts and
attached games `console.log` is left untouched and `log_origin` is anchored at its byte size before the session starts,
so `log_size()` and `log_text()` never read lines from before this session. `filter_lines(text, strict)`: in
single-player every line, SteamIDs masked (`STEAM_x:y:z`, `[U:1:n]`, 17-digit ids); in any other mode only lines of
fixed shapes (`STRICT_SHAPES`: the engine's refusals, `"name" = "value"`, `Map:`, `Clientside Lua startup!`, the
Workshop mount line, `Connected to`, RTXDebug's and rtx_agent's markers, `[ERROR] gmod_mcp...`), the rest counted as
withheld. `refusals_in(text)` finds unknown commands, cheat commands, replicated variables and blocked commands.

## Manager

Holds the sessions (`create` refuses a new one once the server is ending, and its wait for the lock ends when the
server is ending or the call is cancelled, so no game starts for a client that has gone), takes the shared PoC lock
for the first game and keeps it while any session is active (from its
creation, before its host exists, until its game has ended; the wait for the lock never blocks other calls), refuses
a second game of the same copy, and every 5 s reaps sessions whose game ended by itself (idle, crash): the host is told to
leave and the copy is cleaned. `shutdown()` closes every host's input and waits up to 120 s.

Usage: imported only. Tests: [`tests/test_mcp_session.py`](tests/test_mcp_session.py.md).
