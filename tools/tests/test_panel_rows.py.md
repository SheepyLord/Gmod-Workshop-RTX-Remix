# test_panel_rows.py

Every page of the RTX Remix tab can be used in the width that the spawn menu gives it: names above their sliders, tracks and choices over the
whole width, buttons in two lines, also beside an add-on that doubles the letters; and with room each row is the game's own
(`companion/nativeloader/lua/nativeloader/panel_rows.lua`, run under LuaJIT by [`panel_rows_harness.lua`](panel_rows_harness.lua.md)). A form
inside a page has to go through `i18n.PreparePanel` as well.

`python -m unittest tools.tests.test_panel_rows`, or as part of `tools\test.ps1`. The first test needs LuaJIT.
