# test_hotloader_seen.py

Runs the scenarios of [hotloader_seen_harness.lua](hotloader_seen_harness.lua.md) under LuaJIT (skipped without it) and checks that the
add-on loads `seen.lua` in both realms, before the client's worlds. No side effects.

Usage: `python tools/tests/test_hotloader_seen.py`.
