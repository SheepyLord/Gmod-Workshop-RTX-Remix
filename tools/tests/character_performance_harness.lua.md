# character_performance_harness.lua

[The Python test](test_character_performance.py.md) supplies
[the measurement probe](../qa/character_perf.lua.md) as argument one and `server`
or `client` as argument two. Run with `tools\check.ps1 --only test_character_performance`.

Synthetic clocks exercise duplicate frame numbers, late ticks, missing sequence numbers,
focus changes, payload lengths and callback durations. The harness checks that an absent
callback stays absent, replacements survive cleanup, and a pair record shared by two
entities is counted once. It also checks bound seeds, retained loads and separate allocator totals. It uses in-memory stand-ins for both Lua realms, changes no
files and never starts a game. Success prints `PASS` and the realm. LuaJIT exits nonzero
on a failed assertion.
