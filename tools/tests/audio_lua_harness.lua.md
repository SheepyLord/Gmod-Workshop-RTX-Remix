# audio_lua_harness.lua

`luajit audio_lua_harness.lua <audio.lua> <scenario>`: runs the companion's [audio.lua](../../companion/nativeloader/lua/nativeloader/audio.lua.md) with stand-ins for the module
`nlaudio` and the game. Scenarios: `on`, `off`, `missing`, `unknown engine`, `no map`. Prints `ok <scenario>`; any assertion ends it with exit 1. Started by
[test_audio_lua.py](test_audio_lua.py.md).

The on case also checks single placement of packaged NPC voices and the
horizontal mouth offset of a prone character. A missing rig and an unrelated
voice keep their usual placement. No file or audio device is changed.

For `listen`, `matching guest`, `verified only`, `old sender` and `listen missing`,
pass the companion Lua directory as the third argument. The harness runs the
shared file sender and the actual sound autorun. Independent hook tables stand
in for normal and verified scripts. It checks the menu, controller, device and
map lifetimes, including a missing native module and an incomplete send list.

`older host` hooks the menu with the page of a host from before it checked for
its controller, then runs the loader's own `loader/client/bootstrap.lua` with the
verified scripts. One page is there, and it works, in the menu that the game had built
before and after a reload. The host's other page stays.

Every scenario ends with the same check: the module's table is no longer in the
game's globals.
