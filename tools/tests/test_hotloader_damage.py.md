# test_hotloader_damage.py

Checks bullet holes in Model Hotloader characters (GitHub issue 41): phase 2, the natives
([ADR 0444](../../docs/decisions/0444-bullet-holes-painted-by-the-hotloaders-natives.md)), and phase 3, the hits in the game
([ADR 0448](../../docs/decisions/0448-bullet-holes-from-the-games-hits.md)), with what the review before the merge changed
([ADR 0453](../../docs/decisions/0453-bullet-holes-before-anyone-turns-them-on.md)). The natives' own C++ test (`mmdhl_damage_tests`,
CTest `damage`, in the part's source) runs in their build; this file reads the source, the Lua and the catalogs, and runs
[hotloader_damage_harness.lua](hotloader_damage_harness.lua.md) under LuaJIT (skipped without LuaJIT).

- `test_bindings_are_registered_on_the_client_only`: `DamageAvailable`, `DamageHit`, `DamageProbe`, `DamageClear`,
  `DamageRebuild`, `DamageCollect`, `DamagePrepare`, `DamageBeneath`, `DamageParts`, `DamageInfo` and `DamageStats` are defined in
  `module.cpp` and registered once, in its client-only list.
- `test_the_mask_is_set_only_around_a_damaged_parts_damaged_triangles`: `renderer.cpp`'s `executeItem` draws a part with
  holes twice, sets the mask only for the second pass on the live buffers' and the stream path's draws and clears it
  after; a frozen character's cached meshes are never used for a damage pass; a pass's index lists and buffers follow
  the damage revision.
- `test_a_layer_is_drawn_beneath_holes_that_open_onto_nothing`
  ([ADR 0464](../../docs/decisions/0464-a-layer-beneath-holes-and-where-a-cut-ends.md)): the two passes beneath a hole are never
  drawn in shadow or edge passes, under translucent cloth or twice for a part's soft copy; they are moved in, take the
  skin's own texture coordinates and buffers of their own; the skin is never waited for by a frame, only when the module
  closes.
- `test_the_header_the_test_target_and_retired_masks`: the copy of the runtime's C types, the retirement time, the C++
  test's target; a rebuild publishes the new masks before it retires the old ones.
- `test_the_add_on_loads_it_in_both_realms`: the autorun sends both files and includes `damage.lua` in both realms and
  `damage_ui.lua` on clients; `ui.lua`'s sub-tab and Utilities section; the render guard's list names both files.
- `test_the_switch_is_on_and_the_test_commands_wait_for_theirs`: `mmdhl_damage` is 1 (ADR 0530); the test commands refuse
  until `mmdhl_damage_test` is 1.
- `test_the_settings_defaults_and_what_is_kept_of_them`, `test_nothing_runs_while_the_switch_is_off`,
  `test_the_server_sends_carriers_hits_on_their_bones`, `test_the_client_paints_limits_and_clears`: the harness's
  `settings`, `off`, `server` and `client` scenarios.
- `test_how_fine_holes_are_goes_by_the_players_graphics`: its `resolution` scenario (ADR 0583).
- `test_off_and_on_again_brings_the_holes_back`, `test_a_corpse_keeps_its_holes_when_the_player_lives_again_at_once`: its
  `offon` and `respawn` scenarios.
- `test_no_setting_is_archived`: no `mmdhl_damage` console variable in any of the add-on's files carries the archive flag.
- `test_the_server_keeps_logs_for_later_corpses_and_copies`, `test_the_client_replays_logs_and_keeps_corpses_holes`:
  its `log` and `replay` scenarios (phase 4,
  [ADR 0450](../../docs/decisions/0450-bullet-holes-for-later-players-corpses-and-copies.md); the poses,
  [ADR 0451](../../docs/decisions/0451-a-hit-painted-later-is-traced-in-the-pose-it-was-made-in.md)).
- `test_every_phrase_is_in_the_catalogs`: every `damage.*` key the two Lua files use, and `physics.subtab.damage`, is in
  the seven `mmdhl.properties` catalogs, and `i18n.lua` names the two right-click entries in the player's choice of language.
- `test_the_standalone_add_on_leaves_carriers_alone`: the Procedural Bodygroup Destruction add-on's
  `BBS.GetDamageTargetKind` returns nothing for a Model Hotloader carrier before it looks at the class.
- `test_nobody_is_told_that_it_is_off_or_experimental`: off and not announced from 2026-12-20 on, on by default and
  announced since the user's request of 2026-12-24 (ADR 0530): no phrase of the settings page in the seven catalogs, no
  English line above a translation and no console help calls it experimental or off by default, and the README has its line.

Usage: `python -m unittest tests.test_hotloader_damage` from `tools`. No side effects. Exit code 0 when every check passes.
