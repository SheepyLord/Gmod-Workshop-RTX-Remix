# test_debug_commands.py

Unit tests for the companion's debug commands (ADR 0336): `nativeloader_debug_report` and the unsigned probe runner
`nativeloader_debug_run`, in
[`nativeloader_debug.lua`](../../companion/nativeloader/lua/autorun/client/nativeloader_debug.lua.md). Each test runs
one scenario of [`debug_commands_harness.lua`](debug_commands_harness.lua.md) under LuaJIT, and one checks that the
render guard lists the script among the package's own Lua.

Usage: `python -m unittest test_debug_commands` from `tools/tests` (part of `tools\test.ps1`). Skipped without LuaJIT.
Exercises single-player probes, multiplayer refusal before file access, and read-only session reports. No game or
on-disk probe files are used. Exit code 0 when every test passes.
