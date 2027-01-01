"""ADR 0295: realistic ragdoll joints for Model Hotloader ragdolls (on by default since ADR 0530). Runs
hotloader_anatomy_harness.lua under LuaJIT. See test_hotloader_anatomy.py.md."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
LUA = REPO / 'packages/model-hotloader/mmd_hotloader/lua/mmdhl'
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class AnatomyTests(unittest.TestCase):
    def run_lua(self, scenario):
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('hotloader_anatomy_harness.lua')), scenario,
                                 str(LUA)], cwd=REPO, capture_output=True, encoding='utf-8', errors='replace', timeout=120)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)
        return result.stdout

    def test_sustained_passive_resistance_localizes_and_releases(self):
        self.run_lua('strain_pose')

    def test_strain_reason_tracks_the_selected_joint_at_display_precision(self):
        self.run_lua('strain_readout')

    def test_coupled_strain_is_body_relative_and_mirrors_with_the_limb(self):
        self.run_lua('strain_coupling')

    def test_supported_arm_local_load_and_sensitivity_overrides(self):
        self.run_lua('strain_arms')

    def test_only_the_gesturing_wrist_defers_an_unloaded_excursion(self):
        self.run_lua('strain_gesture')

    def test_a_get_up_clip_or_brief_look_yields_to_real_obstruction(self):
        self.run_lua('strain_motion')

    def test_posture_duration_hysteresis_and_duplicated_observations(self):
        self.run_lua('strain_time')

    def test_the_driver_shares_passive_moments_before_muscle_effort(self):
        self.run_lua('strain_driver')

    def test_a_pinned_or_sleeping_body_feels_the_pose_without_a_wake(self):
        self.run_lua('strain_freeze')

    def test_a_sleeping_pose_requires_its_original_joint_inputs(self):
        self.run_lua('strain_sleep_mapping')

    def test_stage_switches_missing_joints_and_disabled_features(self):
        self.run_lua('strain_awareness')

    def test_local_pressure_amplifies_only_existing_joint_resistance(self):
        self.run_lua('strain_load')

    def test_mass_changes_preserve_current_buoyancy(self):
        self.run_lua('buoyancy_handoff')

    def test_source_angles_round_trip(self):
        self.run_lua('angles_source')

    def test_swing_and_twist(self):
        self.run_lua('swing_twist')

    def test_the_characters_frame_and_palms(self):
        self.run_lua('frame_and_palm')

    def test_a_hand_without_a_palm_refuses_the_plan_without_an_error(self):
        self.run_lua('no_palm')

    def test_angles_of_known_poses_on_both_sides(self):
        self.run_lua('angles_injected')

    def test_one_joint_moments_rise_at_the_ends_only(self):
        self.run_lua('moment_shape')

    def test_riener_and_edrich_values_and_couplings(self):
        self.run_lua('riener')

    def test_impulses_are_internal_and_finite(self):
        self.run_lua('step_internal')

    def test_a_spread_leg_is_pulled_back_and_settles(self):
        self.run_lua('step_returns')

    def test_the_upper_arm_respects_the_chest_and_the_players_limits(self):
        self.run_lua('upper_arm')

    def test_a_thigh_folded_past_its_swing_end_is_pushed_back(self):
        self.run_lua('hip_fold')

    def test_a_joints_reaction_stays_on_its_own_bodies(self):
        self.run_lua('step_reactions')

    def test_the_light_joints_push_no_hand_or_foot_held_past_a_soft_end(self):
        self.run_lua('light_joints')

    def test_the_joints_do_no_work_round_a_closed_loop(self):
        self.run_lua('passive')

    def test_a_body_several_joints_share_is_not_corrected_once_by_each(self):
        self.run_lua('step_in_turn')

    def test_fingers_at_the_bind_pose_flex_towards_the_palm(self):
        self.run_lua('fingers_bind')

    def test_fingers_rest_and_follow_the_wrist(self):
        self.run_lua('fingers_rest')

    def test_fingers_sag_a_little_with_gravity(self):
        self.run_lua('fingers_gravity')

    def test_fingers_give_way_to_a_surface(self):
        self.run_lua('fingers_contact')

    def test_a_thumb_bends_the_way_its_pad_faces_on_any_model(self):
        self.run_lua('thumbs')

    def test_relaxed_fingers_come_to_rest_clear_of_their_limits(self):
        self.run_lua('fingers_settle')

    def test_the_server_switch(self):
        self.run_lua('switch_server')

    def test_the_client_switch_and_posed_hands(self):
        self.run_lua('switch_client')

    def test_physical_fingers_take_a_ragdoll_from_the_relaxed_fingers(self):
        self.run_lua('fingers_physical')

    def test_fingers_a_server_update_put_back_are_posed_again(self):
        self.run_lua('fingers_wiped')

    def test_finger_contact_off_by_default_and_the_experimental_tab(self):
        self.run_lua('client_defaults')

    def test_a_still_ragdoll_sleeps_until_woken(self):
        self.run_lua('rest')

    def test_an_elbow_does_not_bend_to_the_side(self):
        self.run_lua('elbow_side')

    def test_muscles_pull_in_the_step_and_do_not_count_as_rest(self):
        self.run_lua('muscles')

    def test_limpness_lets_go_inside_the_range_only(self):
        self.run_lua('limpness')

    def test_two_joint_muscles_follow_the_coupling_setting(self):
        self.run_lua('coupling')

    def test_a_calf_over_an_edge_rests_as_in_the_thomas_test(self):
        self.run_lua('edge_calf')

    def test_stiffness_body_parts_and_damping(self):
        self.run_lua('settings_step')

    def test_rest_by_body_group_and_the_sleep_setting(self):
        self.run_lua('rest_groups')

    def test_the_finger_curl_setting(self):
        self.run_lua('finger_curl')

    def test_high_heels_read_from_the_anatomical_neutral(self):
        self.run_lua('heel')

    def test_body_weights_on_and_off(self):
        self.run_lua('weights')

    def test_a_hanging_ragdoll_rests_later(self):
        self.run_lua('rest_hanging')

    def test_ragdolls_that_touch_are_put_to_sleep_together(self):
        self.run_lua('rest_together')

    def test_a_limb_that_bears_her_has_the_carriers_weight(self):
        self.run_lua('bears')

    def test_the_report_names_heels_and_weights(self):
        self.run_lua('report')

    def test_the_defaults_and_their_one_move(self):
        self.run_lua('defaults_migration')

    def test_what_the_ragdoll_editor_set_stays(self):
        self.run_lua('weights_edited')

    def test_a_resting_ragdolls_fingers_ask_for_little(self):
        self.run_lua('fingers_at_rest')

    def test_no_hook_is_added_inside_the_event_that_runs(self):
        self.run_lua('taken_inside_a_tick')

    def test_a_release_is_calm(self):
        self.run_lua('calm_release')

    def test_nothing_runs_without_a_ragdoll(self):
        self.run_lua('nobody_here')

    def test_anatomical_hard_ranges_widen_scmi_and_step_aside(self):
        self.run_lua('hard_limits')

    def test_a_spawn_profile_is_untouched_unless_both_are_on(self):
        self.run_lua('spawn_physics')

    def test_the_joints_act_inside_the_physics_step(self):
        self.run_lua('driver')

    def test_a_body_retired_within_a_physics_step_does_not_end_the_joints(self):
        self.run_lua('driver_retired')


if __name__ == '__main__':
    unittest.main()
