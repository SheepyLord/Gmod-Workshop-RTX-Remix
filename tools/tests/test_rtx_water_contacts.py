"""RTX Water's contacts: bodies in water, made up and measured under LuaJIT (ADR 0541). See test_rtx_water_contacts.py.md."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
ADDON = REPO / 'packages/fixes/garrysmod/garrysmod/addons/rtx_water/lua'
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class WaterContactTests(unittest.TestCase):
    def run_lua(self, scenario):
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('rtx_water_contacts_harness.lua')),
                                 str(ADDON / 'rtx_water'), scenario], cwd=REPO, capture_output=True, encoding='utf8',
                                errors='replace', timeout=120)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_a_flat_fall_is_one_hit_as_fast_as_the_body_fell(self):
        self.run_lua('fall')

    def test_a_thing_thrown_in_the_moment_it_was_made_splashes(self):
        self.run_lua('thrown')

    def test_a_hand_set_down_slowly_shows_and_a_trunk_does_not(self):
        self.run_lua('light')

    def test_a_body_lifted_out_pours_then_drips_then_dries(self):
        self.run_lua('drips')

    def test_strings_over_land_end_at_its_floor_and_wet_it(self):
        self.run_lua('ashore')

    def test_who_hangs_upright_sheds_the_water_at_feet_and_hands(self):
        self.run_lua('hang')

    def test_who_gets_wet_a_second_time_and_who_finds_no_place(self):
        self.run_lua('rewet')

    def test_a_blast_that_nobody_hears_is_a_blast(self):
        self.run_lua('unheard')

    def test_the_render_queue_may_refuse_for_a_moment(self):
        self.run_lua('refused')

    def test_a_body_that_bobs_is_not_hit_by_its_own_waves(self):
        self.run_lua('bob')

    def test_what_is_thrown_in_or_torn_out_is_noticed_however_fast(self):
        self.run_lua('flung')

    def test_who_passes_a_raised_basin_on_dry_floor_is_not_in_it(self):
        self.run_lua('beside')

    def test_ponds_far_away_at_nearly_the_same_height_hide_no_pool(self):
        self.run_lua('ponds')

    def test_without_a_core_that_can_the_white_clouds_are_luas(self):
        self.run_lua('clouds')

    def test_too_many_loops_are_silent_not_the_games(self):
        self.run_lua('busy')

    def test_nothing_stays_behind_of_rings_bodies_and_removed_ones(self):
        self.run_lua('leftovers')

    def test_a_boat_throws_its_spray_off_its_bow(self):
        self.run_lua('boat')

    def test_a_body_is_as_wet_as_it_is_also_still_sunk_or_back_again(self):
        self.run_lua('wetness')

    def test_crates_get_wet_up_to_the_waters_line_and_dry(self):
        self.run_lua('wetthings')

    def test_what_floats_dries_from_above_and_the_renderer_knows_where_it_is(self):
        self.run_lua('wetwater')

    def test_a_body_is_wet_part_by_part_and_a_crate_on_the_side_of_the_splash(self):
        self.run_lua('wetparts')

    def test_what_is_somewhere_else_all_at_once_is_not_in_the_water_any_more(self):
        self.run_lua('elsewhere')

    def test_past_a_tank_higher_than_a_head_nobody_gets_wet(self):
        self.run_lua('tank')

    def test_air_from_a_mouth_under_water_for_who_drowns(self):
        self.run_lua('mouth')

    def test_water_that_is_coughed_up(self):
        self.run_lua('spit')

    def test_who_becomes_a_ragdoll_stays_wet(self):
        self.run_lua('same')

    def test_a_splash_wets_who_stands_beside_it(self):
        self.run_lua('reached')

    def test_every_effect_goes_by_its_own_switch(self):
        self.run_lua('switches')

    def test_how_long_things_stay_wet_is_the_players(self):
        self.run_lua('drying')

    def test_the_server_says_how_high_the_water_stands(self):
        self.run_lua('surface')

    def test_the_packages_sounds_are_told_when_the_first_body_is_near(self):
        self.run_lua('ahead')

    def test_a_shard_that_falls_into_the_water(self):
        self.run_lua('touch')

    def test_behind_a_bank_nothing_falls_from_the_lakes_height(self):
        self.run_lua('behind')

    def test_two_hundred_things_over_the_water_cost_no_frame_anything(self):
        self.run_lua('idle')

    def test_a_still_thing_is_only_looked_at_now_and_then(self):
        self.run_lua('still')

    def test_corpses_gibs_and_grenades_count_and_hidden_helpers_do_not(self):
        self.run_lua('kinds')

    def test_five_bodies_at_once_stay_within_the_budgets(self):
        self.run_lua('many')

    def test_a_core_that_throws_the_water_of_bodies_is_left_to_do_it(self):
        self.run_lua('core')

    def test_without_a_native_core_lua_makes_waves_and_water_by_itself(self):
        self.run_lua('lua')

    def test_splashes_off_throws_nothing_and_keeps_the_waves(self):
        self.run_lua('off')

    def test_dragging_has_one_loop_that_ends(self):
        self.run_lua('drag')

    def test_the_head_and_the_whole_body_going_under_and_coming_out_are_told(self):
        self.run_lua('head')

    def test_a_ragdoll_under_water_lets_a_few_breaths_go(self):
        self.run_lua('breath')

    def test_a_blast_is_heard_once_and_only_near_water(self):
        self.run_lua('blast')

    def test_mist_is_not_cut_off_where_it_meets_the_water(self):
        self.run_lua('mist')

    def test_a_crate_rides_a_wave_and_only_the_host_may_move_it(self):
        self.run_lua('ride')

    def test_the_packages_own_sounds_are_asked_for_by_kind_and_strength(self):
        self.run_lua('sounds')

    def test_the_games_own_splash_is_left_out_only_while_ours_is_heard(self):
        self.run_lua('mute')

    def test_only_admitted_hits_claim_the_splash_on_the_same_floor(self):
        self.run_lua('admission')

    def test_material_and_scattering_follow_the_active_preset(self):
        self.run_lua('palette')

    def test_old_first_run_values_move_once_and_choices_stay(self):
        self.run_lua('defaults')

    def test_wet_feet_leave_soles_that_fade_and_a_wet_body_a_puddle(self):
        self.run_lua('prints')

    def test_blood_under_water_is_a_cloud(self):
        self.run_lua('blood')

    def test_water_runs_down_your_own_view_when_you_come_up(self):
        self.run_lua('lens')

    def test_a_character_stands_on_the_water_on_a_plate_nobody_else_touches(self):
        self.run_lua('stand')

    def test_the_settings_page_names_settings_there_are_and_greys_what_does_nothing(self):
        self.run_lua('menu')

    def test_a_sample_of_a_body_leaves_no_garbage(self):
        self.run_lua('cost')

    # Source draws (the renderer switch): the shipped draw hook with the views of a frame in the engine's order.

    def test_who_stands_over_the_lake_in_source_is_not_under_water(self):
        # The first view of a frame is the water's mirror, whose eye lies in the lake: every hit sounded dull, and drops fell
        # past the player's eyes at each switch back to RTX.
        self.run_lua('views')

    def test_a_hit_in_source_makes_one_splash(self):
        # RTX Water's spray came beside the game's own at the same place, for every shot and every crate.
        self.run_lua('source_hits')

    def test_white_water_in_source_is_thrown_drawn_and_given_back(self):
        self.run_lua('source_white')

    def test_each_renderer_has_its_own_pictures_and_meshes_of_the_spray(self):
        self.run_lua('source_layout')

    def test_the_spray_in_source_is_as_bright_as_the_place(self):
        self.run_lua('source_light')

    def test_wet_marks_stay_through_both_switches(self):
        self.run_lua('source_prints')

    def test_the_older_solver_leaves_wakes_in_source_and_tessellates_nothing(self):
        self.run_lua('source_wakes')

    def test_source_asks_the_core_for_no_more_than_it_shows(self):
        self.run_lua('source_cost')


class WaterFilesTests(unittest.TestCase):
    def test_every_file_of_the_addon_is_loaded_and_sent(self):
        start = (ADDON / 'autorun/rtx_water.lua').read_text(encoding='utf-8')
        for path in sorted((ADDON / 'rtx_water').glob('*.lua')):
            with self.subTest(path.name):
                self.assertIn(f'"rtx_water/{path.name}"', start)


if __name__ == '__main__':
    unittest.main()
