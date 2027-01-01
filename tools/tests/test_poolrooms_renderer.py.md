# test_poolrooms_renderer.py

The gm_poolrooms remaster (`packages/fixes/.../addons/gm_poolrooms_rtx`) while the RTX path tracing box goes off and on.
Before, it knew nothing of the box: with Source's own shaders its unlit ceiling panels, curved tiles and caustics stayed
over the map, and the map's own curved tiles and light shafts stayed hidden. Now Source has the map's own look and the
path tracer the whole remaster again, in the event that brings it back.

```powershell
cd tools
python -I -B lib\hidden_desktop.py -- python -m unittest discover -s tests -p "test_poolrooms_renderer.py"
```

The class converts the add-on's scripts (GLua) into plain Lua with `glua_to_lua` from
[test_glass_map.py](test_glass_map.py.md), once, in a temporary folder under `out\tmp`, and runs
[poolrooms_renderer_harness.lua](poolrooms_renderer_harness.lua.md) with LuaJIT once per scenario and hook order (the
remaster's hook before RTX Water's, and after it). Skipped without LuaJIT.

| Test | Scenario |
|---|---|
| `test_a_session_that_never_switches_is_as_it_was` | `traced`; it passes with the remaster of before the switch too |
| `test_floors_follow_individual_pool_settings_and_their_overrides` | `per_body` |
| `test_source_has_the_maps_look_and_the_way_back_the_remasters_at_once` | `visit` |
| `test_a_map_started_in_source_gets_the_remaster_with_the_first_traced_view` | `source_start` |
| `test_the_curved_tiles_keep_their_size_where_source_has_only_the_fixed_shaders` | `fixed_only` |
| `test_a_material_without_flags_after_the_reload` | `no_flags` |
| `test_a_switch_before_the_remaster_starts_and_a_quick_reversal` | `early` |
| `test_light_shafts_that_come_while_the_renderer_changes` | `arrivals` |
| `test_waves_switched_while_source_is_shown` | `waves` |
| `test_a_visit_sends_no_setting_so_a_later_choice_of_the_players_stays` | `settings`; it passes with the remaster of before the switch too |
| `test_the_skys_near_fog_keeps_its_own_distance` | `near_fog` |
| `test_leaving_the_map_writes_no_material` | `leaving`, `leaving_traced` |
| `test_the_menus_reload_while_source_is_shown` | `menu_reload` |
| `test_the_maps_water_without_rtx_water` | `own_water` |
| `test_a_guests_own_copy_takes_over_from_the_hosts` | `guest`, `guest_late` |

**Inputs:** the add-on's Lua, its two mesh files and RTX Water's `cl_surface.lua` and `cl_kinds.lua`. **Writes:** the temporary folder, removed afterwards.
**Exit:** unittest's. What the map looks like in either renderer only a game shows.
