# panel_rows_harness.lua

LuaJIT harness for the companion's [`panel_rows.lua`](../../companion/nativeloader/lua/nativeloader/panel_rows.lua.md): stand-ins of a
slider, a choice and a button with the game's rules for docking and letters of two sizes. Run by
[`test_panel_rows.py`](test_panel_rows.py.md).

`luajit panel_rows_harness.lua <companion lua folder> <scenario>` prints `PASS <scenario>`, or fails with a Lua error.

| Scenario | What it shows |
|---|---|
| `slider` | in the menu's own width the name is above and the track uses the page, also after an add-on has doubled the letters; dragged wide it is the game's row to the pixel, and narrow again |
| `choice`, `back`, `button` | the same for a list of choices and for a button's words |
| `knob` | the knob follows its setting at every width: nothing thinks in a hidden panel |
| `steady` | the menu's own width with a scroll bar and without: the rows stay as they are |
| `wide` | with room from the start nothing is touched |
| `field` | a text field beside its name, with room and without, while somebody types |
| `list` | a list with columns, letters that grow after it was laid out |
| `several` | five small buttons in one row, or in lines |
| `strange` | what is no such control is left alone |

The layout has to come to rest in each: one that calls for itself again and again fails.
