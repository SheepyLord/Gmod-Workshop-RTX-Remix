# test_rtx_water_options.py

What a player can turn down or off in RTX Water (`cl_options.lua`, `cl_wet.lua`, `cl_menu.lua`) and how it reaches the renderer
(`companion/nativeloader/lua/nativeloader/renderer_options.lua`), run under LuaJIT by
[`rtx_water_options_harness.lua`](rtx_water_options_harness.lua.md). Needs LuaJIT, else the scenarios are skipped.

`WhoAsksTests` reads the add-on's files: every effect of the page that is not the renderer's has to be asked for (`W.Share("<id>")`) where it is
made. The walk over all pages ([`test_effect_settings.py`](test_effect_settings.py.md)) sees that a control moves its setting, not that anybody
listens to it.

`python -m unittest tools.tests.test_rtx_water_options`, or as part of `tools\test.ps1`.
