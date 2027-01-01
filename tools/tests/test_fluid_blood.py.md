# test_fluid_blood.py

Liquid blood's Lua ([`blood.lua`](../../fluid/addon/lua/nlfluid/blood.lua.md)) without the game. Runs the eighteen scenarios of
[`fluid_blood_harness.lua`](fluid_blood_harness.lua.md) with LuaJIT, and compares what the two sides must agree on: every function that Lua calls is one of
the module's, the numbers of colours, drops and pools are the same, and the six stain patterns that are chosen by name exist.

Reads repository sources and starts LuaJIT only. No game, no network, nothing written. Exit 0 when all pass; the Lua scenarios are skipped without LuaJIT.
