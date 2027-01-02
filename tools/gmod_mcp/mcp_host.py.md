# mcp_host.py

Runs or attaches to one Garry's Mod game for the GMod MCP server, on the desktop the host was started on. For test
copies the server starts it through [`tools/lib/hidden_desktop.py`](../lib/hidden_desktop.py.md); for visible field
starts and attached games it runs directly on the user's desktop. Every window operation of
[`poc_session.py`](../poc_session.py.md) works in both modes: `console_window`/`game_window`, `console` (`WM_COPYDATA`),
and `PrintWindow` captures.

## Usage

```powershell
python -I -B tools\gmod_mcp\mcp_host.py --config <evidence>\host-config.json
```

The config (written by [`mcp_session.py`](mcp_session.py.md)): `root`, `evidence`, `arguments`, `attach_pid` (optional;
attaches to an already-running `Valve001` process instead of launching), `field` (true for the user's own install: backs
up `config.cfg` to `config-before.cfg`, leaves `console.log` intact, passes `SteamAppId=4000`/`SteamGameId=4000` in env
instead of writing `steam_appid.txt`, and disables `settings_back`), `detach_on_eof` (detach instead of quitting when
stdin closes), `watch_health` (off for attached and visible field games so the user's game is never auto-killed),
`idle_seconds` (1800 for test copies; `0` disables idle auto-quit), `hang_grace` (120), `quit_timeout` (90),
`settings_back` (true for test copies, false for field/attached).

## Protocol (stdin and stdout, one JSON object a line)

- Events: `{"event": "launched", "pid", "executable", "desktop"}`, `{"event": "launch_failed", "error"}`,
  `{"event": "ended", "record"}`.
- Requests `{"id", "op", "args"}`, answered `{"id", "ok": true, "result"}` or `{"id", "ok": false, "error",
  "failure"}`, one at a time in order:
  - `state`: running, pid, exit, failed, quitting, idle seconds, desktop, whether the console and game windows exist
    and whether Windows calls the game hung.
  - `send` `{"commands": [...]}`: console text through WM_COPYDATA, each line waiting out a load stall
    (`RunHealth.before_window`); what follows a line that was not delivered is not sent. Answer `delivered`.
  - `capture` `{"path"}`: PrintWindow of the client area, saved as PNG unless it is black (`black: true`, as a game
    without RTX draws on a hidden desktop). No screen-grab fallback: on a hidden desktop that would show the person's
    own screen.
  - `modules`: the game's loaded modules. `ping`.
  - `detach` `{"reason", "commands_before"}`: runs convar-restore commands while the game stays running, writes
    `record.json` with `detached: true` and `game_left_running`, emits `ended`, and leaves without sending `quit` or
    terminating any process.
  - `quit` `{"reason", "commands_before", "settings_back"}`: on an attached host delegates to `detach` unless
    `force_quit_game` is set; on a launched host runs convar restores, optionally restores `config.cfg` (`settings_back`,
    test copies only), sends console `quit`, waits for exit, and stops helpers if needed.

## The end of a game

`finish()` runs once, whichever comes first: a quit, the monitor's idle quit (no request for `idle_seconds`), a
failure (device loss or a hang past the grace: Remix gets 60 s to exit, then the game and helpers are ended), or the
game's own exit. It ends leftover helpers, closes the watchdog, records the exit (`describe_exit`), an error window,
declined crash prompts and crash reports, copies `console.log`, `loader.log`, `status.json` and a changed
`remix-dxvk.log` into the evidence, writes `record.json` and sends `ended`. When stdin closes (the server ended) the
host quits the game the same way; 30 s after `ended` it leaves even if nobody closes its input.

## Side effects

For test copies, writes only what a PoC run writes (`steam_appid.txt` when missing, `cfg/nl_settings_back.cfg` while
settings go back) and moves old `console.log` into evidence. For field starts and attached games, writes no file to the
Steam-managed install (`SteamAppId=4000` is passed in the environment), leaves `console.log` and `config.cfg` untouched
(backing up `config.cfg` into evidence), and detaches rather than killing the game on stdin EOF when `detach_on_eof` is
set. Exit codes: 0, 1 when the game could not be launched or attached, 2 for usage.

Tests: [`tests/test_mcp_host.py`](tests/test_mcp_host.py.md).
