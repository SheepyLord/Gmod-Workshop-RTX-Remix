# rtx_water_options_harness.lua

LuaJIT harness for what a player can turn down or off in RTX Water: the shipped `cl_options.lua`, `cl_wet.lua` and `cl_menu.lua`,
and the companion's `nativeloader/renderer_options.lua`, with the game stood in. Saved settings and files under `data/` outlive a
map (`map()`), Lua's state does not. Run by [`test_rtx_water_options.py`](test_rtx_water_options.py.md).

`luajit rtx_water_options_harness.lua <rtx_water lua folder> <companion lua folder> <scenario>` prints `PASS <scenario>` and
exits 0, or fails with a Lua error.

| Scenario | What it shows |
|---|---|
| `share` | every effect answers 1 as made, its share when changed, 0 while the large switch is off; the player's numbers stay; the reset puts all back |
| `renderer` | nothing is written to the renderer that nobody changed; what was changed once is told at every start, at its default too; the large switch and back |
| `foam` | the foam in detail in percent of the renderer's numbers, the choice that sets several of them, wind waves off |
| `waters` | the line with what was found on the map, and the choice for the water one looks at |
| `dragged` | a dragged slider writes at most ten times a second and ends at its last value |
| `older` | an option the renderer refuses is asked once a map; a renderer that is not ready is waited for, not for ever |
| `wet` | a floating crate: half as wet, dry at once at 0 with no hook left, wet again when it is turned on; also without splashes |
| `wetlook` | a renderer that has the strength of the wet look itself: the look changes, the thing stays as wet as it is |
| `drying` | the course of drying at 90 seconds as made, and the same in a quarter of the time |
| `page` | every effect has its control; boxes and sliders follow each other; what does nothing is grey |
| `greys` | which rows can be used with everything on, without a look of one's own, without the effects and without the waves of bodies |

Reads only its two source folders. No game, no files written.
