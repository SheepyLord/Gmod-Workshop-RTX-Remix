# test_audio_lua.py

Runs [audio_lua_harness.lua](audio_lua_harness.lua.md) for each of its scenarios under LuaJIT: the map is read in pieces of 1 MB at most and exactly where the module asks, surface
properties and hulls reach it, the settings are handed over as it wants them, voices get the place of the eyes, doors count and cans do not; switched off nothing is loaded, and without the
module, with an unknown engine or an unreadable map the rest goes on. Skipped without LuaJIT. No files, no game.
