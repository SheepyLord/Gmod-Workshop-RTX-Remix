# test_speedups.py

Runs every scenario of [`speedups_harness.lua`](speedups_harness.lua.md) against the companion's
`client/nativeloader_spawnicons.lua`, `client/` and `server/nativeloader_luajit.lua`, and `client/` and
`server/nativeloader_sqlite.lua` (ADRs 0403-0405), one subtest each.

Usage from the repository root: `python -I -m unittest discover -s companion/tests -p test_speedups.py`. Needs LuaJIT
(found as in `test_mmd_alpha.py`); skipped when it is not installed. Each run has a thirty-second timeout. Changes no
files, game or network. unittest exits zero on success, nonzero on a failure; the repository's companion checks discover
it with the other tests there.
