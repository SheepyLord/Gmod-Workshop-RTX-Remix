# test_renderer_switch.py

The switch between RTX path tracing and Vanilla (Source), offline.

The multiplayer cases include a guest with and without the mirror channel. The reload cases include the host's
controller with a guest's menu, with and without a second copy of the map pack, a missing map hook during
restart and a switch already in progress. Only actual renderer changes and the initial view should reach the
host. The menu tests cover a request for single-sample targets before the first upscaled frame.

```powershell
python -m unittest discover -s tools/tests -p test_renderer_switch.py
```

Needs LuaJIT on PATH or in its standard local installation, and Node.js for the page test; without one its tests are
skipped. Starts only those two and changes no game and no setting. Exit 0 on success.

| Test | Checks |
|---|---|
| `test_overlay_and_spawn_menu_share_one_controller` | [Client, overlay and renderer](character_renderer_harness.lua.md) with delayed submission, refused acknowledgements, clicks during a failed replay, guest reversals, unavailable capabilities and retry |
| `test_switch` | the [controller](../../companion/nativeloader/lua/autorun/client/nativeloader_renderer.lua.md) in a mocked game, one scenario after the other ([the harness](renderer_switch_harness.lua.md) lists them) |
| `test_the_in_game_probes_can_pass_and_can_fail` | the [reversal probe](../qa/renderer_reversal_probe.lua.md) and the [switch probe](../qa/renderer_switch_probe.lua.md) pass in a game that does everything right, and report a failure for each fault they are there to find |
| `test_the_panel_names_the_controllers_pause` | the panel's text and the controller have the same number of seconds between two switches on a server |
| `test_the_menu_chooses_the_renderer_and_turns_msaa_off` | the renderer of the next map, MSAA and Source's lights on models: the [menu script](../../companion/nativeloader/lua/nativeloader/menu/renderer.lua.md) in a mocked menu ([its harness](renderer_menu_harness.lua.md)) |
| `test_the_panel_keeps_clear_of_everything_on_the_home_page` | where its panel goes on the home page ([the page's harness](renderer_menu_page.js.md)) |
| `test_gui_backing_is_restored_without_repeating_the_material_scan` | the return to RTX repairs the console's brushes and does not scan all materials again |
| `test_halos_belong_to_the_source_shaders` | the package's halo wrapper lets halos through with Source's shaders only, and stays out of a start without RTX |
