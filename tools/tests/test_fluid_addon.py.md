# test_fluid_addon.py

The game's side of simulated fire and smoke ([`fluid/`](../../fluid/README.md)).

- **Scenarios:** the add-on's own files in a stand-in game, one LuaJIT process for each scenario of [`fluid_harness.lua`](fluid_harness.lua.md); a scenario that is not listed here fails.
- **Words:** the six catalogs are whole, and the shipped Lua table is made of them; the large switch says the same on the page and on New effects.
- **Shared numbers:** kinds, flags and limits in the Lua are those of `fluid/native/rtx_fluid_api.h`, and that header is the runtime's, once a patch in `runtime/` brings it (skipped until then).
- The first line that every part has, and the network's class of each kind.

`python -m unittest tools.tests.test_fluid_addon`, or as part of `tools\test.ps1`. The scenarios need LuaJIT. About a second.
