"""Offline R7-C scene, bullet and debris integration regressions; never starts a game."""
from pathlib import Path
import subprocess
import unittest

from test_glass_map import luajit

REPO = Path(__file__).resolve().parents[2]
LUA = REPO / 'glass/addon/lua'


@unittest.skipUnless(luajit(), 'LuaJIT is not installed')
class GlassInteractionTests(unittest.TestCase):
    def run_case(self, case):
        result = subprocess.run([luajit(), str(REPO / 'tools/tests/glass_interaction_harness.lua'),
                                 str(LUA), case], cwd=REPO, capture_output=True, encoding='utf-8', timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('interaction ' + case + ' OK', result.stdout)

    def test_collision_flags_default_living_exclusion_and_independent_categories(self):
        self.run_case('scene_flags')

    def test_living_hulls_ragdoll_bones_prop_shapes_and_physics_replacement(self):
        self.run_case('scene_kinds')

    def test_what_a_flying_or_spectating_player_carries_passes_through_broken_glass(self):
        # The user's report of 2026-11-14: a noclipping player's weapons pushed the pieces as props.
        self.run_case('scene_ghost_carries')

    def test_things_that_stand_still_are_not_asked_again_in_every_frame(self):
        self.run_case('scene_still')

    def test_scene_candidate_body_shape_region_and_cleanup_bounds(self):
        self.run_case('scene_caps')

    def test_remote_ragdoll_hitboxes_oriented_boxes_and_bad_convex_fallback(self):
        self.run_case('scene_fallback')

    def test_sweep_lookahead_direction_distance_box_upgrade_and_counter_bounds(self):
        self.run_case('scene_sweep_bounds')

    def test_fast_capture_rows_push_a_real_sleeping_jolt_pile_one_way(self):
        replay = REPO / 'out/build/win64-release/glass/native/nl_glass_scene_replay.exe'
        if not replay.is_file():
            replay = REPO / 'out/build/win64-debug/glass/native/nl_glass_scene_replay.exe'
        if not replay.is_file():
            self.skipTest('build the native scene replay with tools/build.ps1 first')
        for case in ('scene_fast_replay', 'scene_fast_crowded_replay'):
            for dt in (1 / 60, 1 / 30):
                with self.subTest(case=case, dt=dt):
                    capture = subprocess.run([luajit(), str(REPO / 'tools/tests/glass_interaction_harness.lua'),
                                              str(LUA), case, str(dt)], cwd=REPO,
                                             capture_output=True, encoding='utf-8', timeout=30)
                    self.assertEqual(capture.returncode, 0, capture.stdout + capture.stderr)
                    snapshots = capture.stdout.split('REPLAY_BEGIN\n', 1)[1].split('REPLAY_END', 1)[0]
                    for setting in ([], ['--off']):
                        result = subprocess.run([str(replay), *setting], input=snapshots, cwd=REPO,
                                                capture_output=True, encoding='utf-8', timeout=30)
                        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                        self.assertIn('frames=36', result.stdout)

    def test_loose_glass_may_lie_on_what_stands_there(self):
        self.run_case('scene_bears')

    def test_what_nothing_runs_into_holds_no_glass(self):
        self.run_case('scene_air')

    def test_recent_glass_pvs_source_endpoint_and_unchanged_weapon_callback(self):
        self.run_case('bullets_filter')

    def test_a_bullet_goes_on_behind_the_glass(self):
        self.run_case('bullets_go_on')

    def test_per_shooter_global_and_interest_region_caps(self):
        self.run_case('bullets_rate')

    def test_clients_receive_only_server_traces_and_send_no_requests(self):
        self.run_case('bullets_client')

    def test_client_owned_interest_refreshes_after_60_seconds_and_expires(self):
        self.run_case('bullets_interest')

    def test_claimed_regions_reach_only_players_whose_pvs_or_surroundings_hold_the_shot(self):
        self.run_case('bullets_visibility')

    def test_real_client_interest_cadence_cleanup_and_empty_fast_path(self):
        self.run_case('bullets_client_interest')

    def test_stock_crowbar_and_stunstick_observe_real_swing_and_coalesce(self):
        self.run_case('melee_stock')

    def test_trace_swep_observer_preserves_source_clip_trace_and_returns(self):
        self.run_case('melee_swep')

    def run_manager(self, case):
        result = subprocess.run([luajit(), str(REPO / 'tools/tests/glass_debris_harness.lua'), str(LUA),
                                 str(REPO / 'tools/qa/glass_debris_jolt_probe.lua'), case],
                                cwd=REPO, capture_output=True, encoding='utf-8', timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('interaction manager ' + case + ' OK', result.stdout)

    def test_damage_bursts_adopt_children_at_one_replacement_per_frame(self):
        self.run_manager('interaction_manager')

    def test_archived_collision_migration_preserves_mask_and_master_once(self):
        self.run_manager('collision_settings')

    def test_break_bursts_spread_creation_without_busy_access_or_expiry_extension(self):
        self.run_manager('load_queue')

    def test_adaptive_detail_keeps_exact_area_all_parts_and_nearby_detail(self):
        self.run_manager('load_area')

    def test_real_50_pane_fractures_keep_budget_while_cutting_rigid_instances(self):
        self.run_manager('load_manager')

    def test_oldest_first_budget_minimum_size_refusal_and_one_piece_budget(self):
        self.run_manager('interaction_budget')

    def test_descendants_inherit_original_deadline_and_lifetime_changes(self):
        self.run_manager('interaction_lifetime')

    def test_disable_during_worker_clears_interaction_but_preserves_blast_push(self):
        self.run_manager('interaction_off')

    def test_client_ray_queue_per_frame_cap_expiration_and_input_validation(self):
        self.run_manager('interaction_rays')

    def test_qa_fixtures_stats_format_and_per_pane_minimum_size_metadata(self):
        self.run_manager('interaction_qa')


if __name__ == '__main__':
    unittest.main()
