# test_debug_commands.py

Unit tests for the companion's debug commands (ADR 0336): `nativeloader_debug_report` and the unsigned probe runner
`nativeloader_debug_run`, in
[`nativeloader_debug.lua`](../../companion/nativeloader/lua/autorun/client/nativeloader_debug.lua.md). Each test runs
one scenario of [`debug_commands_harness.lua`](debug_commands_harness.lua.md) under LuaJIT, and one checks that the
render guard lists the script among the package's own Lua.

Usage: `python -m unittest test_debug_commands` from `tools/tests` (part of `tools\test.ps1`). Skipped without LuaJIT.
No game, no files outside the harness's memory; exit code 0 when every test passes.
