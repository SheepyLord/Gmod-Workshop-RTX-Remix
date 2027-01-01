# test_audio_lua.py

Runs [audio_lua_harness.lua](audio_lua_harness.lua.md) for each of its scenarios under LuaJIT: the map is read in pieces of 1 MB at most and exactly where the module asks, surface
properties and hulls reach it, the settings are handed over as it wants them, voices get the place of the eyes, doors count and cans do not; switched off nothing is loaded, and without the
module, with an unknown engine or an unreadable map the rest goes on. Skipped without LuaJIT. No files, no game.

Run `python tools/tests/test_audio_lua.py` through the hidden desktop helper.
The listen-server and guest cases also exercise the file sender and the audio
page with simultaneous normal and private hook sets, also against an older host. The test reports assertion
failures via unittest and exits nonzero on failure.
