# mcp_host.py

Runs one Garry's Mod game for the GMod MCP server, on the desktop the host was started on. The server starts it
through [`tools/lib/hidden_desktop.py`](../lib/hidden_desktop.py.md), so the host and the game it launches share a
desktop that is never shown, and every window operation of [`poc_session.py`](../poc_session.py.md) works there as
it does in a PoC run: `console_window`/`game_window`, `console` (WM_COPYDATA), the `CrashPromptWatchdog`, `RunHealth`,
`settings_back`, `stop_ours`, `keep_crash_reports`.

## Usage

```powershell
python -I -B tools\gmod_mcp\mcp_host.py --config <evidence>\host-config.json
```

The config (written by [`mcp_session.py`](mcp_session.py.md)): `root`, `evidence`, `arguments`, `idle_seconds`
(1800), `hang_grace` (120), `quit_timeout` (90), `settings_back` (true).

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
  - `quit` `{"reason", "commands_before", "settings_back"}`: the commands (the server's convar restores), the field
    game's `config.cfg` executed and written (Steam Cloud keeps one `config.cfg` for every install), console `quit`,
    a bounded exit wait, then the game and its helpers ended if needed.

## The end of a game

`finish()` runs once, whichever comes first: a quit, the monitor's idle quit (no request for `idle_seconds`), a
failure (device loss or a hang past the grace: Remix gets 60 s to exit, then the game and helpers are ended), or the
game's own exit. It ends leftover helpers, closes the watchdog, records the exit (`describe_exit`), an error window,
declined crash prompts and crash reports, copies `console.log`, `loader.log`, `status.json` and a changed
`remix-dxvk.log` into the evidence, writes `record.json` and sends `ended`. When stdin closes (the server ended) the
host quits the game the same way; 30 s after `ended` it leaves even if nobody closes its input.

## Side effects

Writes to the copy only what a PoC run writes (`steam_appid.txt` when missing, `cfg/nl_settings_back.cfg` while
the settings go back); moves the copy's old `console.log` into the evidence before the launch. Never starts a game of
a copy whose game already runs. Exit codes: 0, 1 when the game could not be launched, 2 for usage.

Tests: [`tests/test_mcp_host.py`](tests/test_mcp_host.py.md).
