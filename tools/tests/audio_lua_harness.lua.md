# audio_lua_harness.lua

`luajit audio_lua_harness.lua <audio.lua> <scenario>`: runs the companion's [audio.lua](../../companion/nativeloader/lua/nativeloader/audio.lua.md) with stand-ins for the module
`nlaudio` and the game. Scenarios: `on`, `off`, `missing`, `unknown engine`, `no map`. Prints `ok <scenario>`; any assertion ends it with exit 1. Started by
[test_audio_lua.py](test_audio_lua.py.md).

The on case also checks single placement of packaged NPC voices and the
horizontal mouth offset of a prone character. A missing rig and an unrelated
voice keep their usual placement. No file or audio device is changed.
