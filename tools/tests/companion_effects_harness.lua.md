# companion_effects_harness.lua

LuaJIT harness for the RTX Remix tab's page **New effects**: the shipped `nativeloader_effects.lua` and `renderer_options.lua` with a
stand-in game, water, glass, fire and smoke, and character add-on. Run by [`test_companion_effects.py`](test_companion_effects.py.md).

`luajit companion_effects_harness.lua <companion lua folder> <scenario>` prints `PASS <scenario>` and exits 0, or fails with a Lua
error. Scenarios: `page` (every switch has its words and opens its page), `switches` (off, and on again as it was; the boxes follow
what others change; the reset), `everything` (one button puts every setting of every page back, after a question), `window` (the same page in a window of its own), `guest` (what the host decides is grey and stays), `missing` (add-ons that are not there), `smoke`
(the light on smoke reaches the renderer, and only what was changed). The stand-in's check box disables nothing by itself, as the game's.

Reads only its source folder.
