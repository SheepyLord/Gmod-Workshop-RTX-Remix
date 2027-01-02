# mcp_copies.py

Which Garry's Mod folders the GMod MCP server may drive, the shared PoC lock, and the ledger of what a session put in
a copy.

## Copies

- `is_field(root)`: true when Steam's `appmanifest_4000.acf` names `root` or `root` matches `poc_session.FIELD_ROOT`.
- `known_copies()`: `poc` (`poc_session.DEFAULT_ROOT`), `field` (`poc_session.FIELD_ROOT`), plus entries from the main
  checkout's git-ignored `out\gmod_mcp\copies.json` (`{"copies": {"<name>": "<root>"}}`) and `GMOD_MCP_COPIES`. Names
  are `a-z`, digits, `_` and `-`. Roots stay out of tracked files (AGENTS.md rule 10).
- `refusal(root, allow_field=False)`: why a folder may not be driven: not a Garry's Mod folder, no 64-bit game, or
  the user's own field install unless `allow_field=True` (explicit user request, [ADR 0795](../../docs/decisions/0795-gmod-mcp-field-game-and-attach.md)).
- `resolve(copy, root, main, allow_field=False)`: a tool's `copy` or absolute `root`, checked.
- `main_game_pids(root)` and `find_main_pid(root, pid=None)`: locates the running main game PID owning a `Valve001`
  window (excluding Chromium helpers), validating an explicit `pid` when several games run under `-multirun`.
- `process_command_line(pid)`: best-effort read-only command-line lookup used on attach to detect `-condebug`.
- `describe(root)`: read only: `field`, `refused`, layout (`x86-64` or `main`), bootstrap DLLs, loader `config.json`,
  deployed packages (`state.json`), last activation (`status.json`), `running_games` and `main_pids`.
- `main_checkout()`: `git rev-parse --git-common-dir`'s parent, so worktrees share the lock and the copies list.

## The lock

`PocLock` uses the main checkout's `out\r10\poc.lock` as every PoC driver does: the file is created exclusively and
holds the owner's JSON (`task` `gmod-mcp`, `pid`, `token`, `started`); only the owner removes it. `acquire(wait, games_running, stop)`
retries every 2 s and raises `LockBusy` with the holder (and whether its process is alive), at once when `stop()`
is true (the server is ending, the call was cancelled). A lock of this tool whose
process is gone (the server was killed) is moved aside as `poc.lock.stale-gmod-mcp-<time>` once no game of a known
copy runs; another task's lock is never touched.

## The ledger

`Ledger` keeps `out\gmod_mcp\ledger\<copy>.json` in the main checkout: the paths (relative to the game root) a session
put in the copy, for its own quit or the copy's next start after a killed server. Only these may be listed
(`allowed`): `garrysmod/data/gmod_mcp[/...]`, `garrysmod/addons/gmod_mcp_live[/...]`,
`garrysmod/lua/bin/gm{cl,sv}_<name>_b<n>_win64.dll`, `garrysmod/screenshots/gmod_mcp_*.jpg`,
`garrysmod/data/rtx_debug/{requests,results}/m<16 hex>.json`, `garrysmod/data/rtx_agent/mcp_*.json`; no `..`, no
drive. `clean(keep_into, skip_prefixes=())` copies the live add-on and screenshots into `keep_into`, removes every listed
path not matching `skip_prefixes` and keeps skipped or locked paths listed (used during `detach` while the game still
runs).

Usage: imported only. Side effects: the lock file, the ledger and stale locks of this tool moved aside.
Tests: [`tests/test_mcp_copies.py`](tests/test_mcp_copies.py.md).
