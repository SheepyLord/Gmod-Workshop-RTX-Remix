# mcp_copies.py

Which Garry's Mod folders the GMod MCP server may drive, the shared PoC lock, and the ledger of what a session put in
a copy.

## Copies

- `known_copies()`: `poc` is [`poc_session.py`](../poc_session.py.md)'s default PoC; the main checkout's git-ignored
  `out\gmod_mcp\copies.json` (`{"copies": {"<name>": "<root>"}}`) and the `GMOD_MCP_COPIES` variable (the same JSON,
  or a path to such a file) add or replace entries. Names are `a-z`, digits, `_` and `-`. Roots stay out of tracked
  files (AGENTS.md rule 10).
- `refusal(root)`: why a folder may not be driven: not a Garry's Mod folder, no 64-bit game, or **the install Steam
  manages** (`appmanifest_4000.acf` in its library names it) or poc_session's field root: milestone 1 drives test
  copies only (the user, 2026-12-16).
- `resolve(copy, root)`: a tool's `copy` or absolute `root`, checked.
- `describe(root)`: read only: the layout (`x86-64` with `bin\win64\gmod.exe`, `main` with `gmod_win64.exe`), the
  bootstrap DLLs, the loader's `config.json` (enabled, Remix on, package sources), the deployed generation and
  packages from `state.json`'s `current`, the last start's activation from `status.json`, and running games.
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
drive. `clean(keep_into)` copies the live add-on and screenshots into `keep_into`, removes every listed path and
keeps listed what could not be removed (a module still loaded).

Usage: imported only. Side effects: the lock file, the ledger and stale locks of this tool moved aside.
Tests: [`tests/test_mcp_copies.py`](tests/test_mcp_copies.py.md).
