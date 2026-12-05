# test_debug_commands.py

Unit tests for the companion's debug commands (ADR 0336, ADR 0341, ADR 0343): `nativeloader_debug_report` and the
unsigned probe runner `nativeloader_debug_run`, in
[`nativeloader_debug.lua`](../../companion/nativeloader/lua/autorun/client/nativeloader_debug.lua.md). Each test runs
one scenario of [`debug_commands_harness.lua`](debug_commands_harness.lua.md) under LuaJIT, and one checks that the
render guard lists the script among the package's own Lua.

Usage: `python -m unittest test_debug_commands` from `tools/tests` (part of `tools\test.ps1`). Skipped without LuaJIT.
Exercises probes and reports in single-player and on a listen host, the absence of both commands on another player's
server (ADR 0343), delayed registration on a listen host, removal on host exit and map shutdown, refusal of a saved
callback after host status is lost, and read-only session reports. No game or on-disk probe files are used. Exit code
0 when every test passes.
