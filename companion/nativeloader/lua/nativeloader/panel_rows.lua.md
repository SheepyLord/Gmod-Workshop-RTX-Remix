# panel_rows.lua

Client. Rows of a settings page that can be used in a narrow column. `include("nativeloader/panel_rows.lua")` returns the module;
[`i18n.PreparePanel`](i18n.lua.md) calls it for each slider, choice and button of a page of the RTX Remix tab, so every page has it.

The spawn menu's right column is 460 pixels wide on any screen until somebody drags it, 274 of them a page. The game's slider gives 5/12 of its
row to the name and room to the number: the track had some fifty pixels, and none beside an add-on that enlarges the menu's letters for a
4K screen (found by a critic beside the user's add-ons, 2026-12-24).

| Function | Row | Without room side by side |
|---|---|---|
| `Slider(control)` | a `DNumSlider` | the name above, below it the track over the whole width with the number at its end |
| `Choice(control, label)` | a `DComboBox` and its name, as `DForm:ComboBox` returns them | the name above, the choice as wide as the page |
| `Button(control)` | a `DButton` | its words in as many lines as they need |
| `List(list)` | a `DListView` | lines and head as high as their letters, looked at twice a second while it is seen |
| `Several(row)` | a panel with small buttons (the times of day on Sky and weather) | as many beside each other as can be read, the rest below |

- "Without room" means: the name is wider than its part of the row, the track (the choice) is shorter than eight heights of a letter or 130 pixels,
  or the longest entry of a list does not fit beside its name. It is asked at each layout: a column that is dragged wider gets the game's own
  rows back, unchanged.
- Everything is reckoned in heights of the row's own letters. An add-on that enlarges the menu (GUI Scaler) changes fonts and sizes once,
  some time after the page was built; the next layout is right again.
- A button's `GetText()` holds the line breaks while it has more than one line.

Tested by [`test_panel_rows.py`](../../../../tools/tests/test_panel_rows.py.md).
