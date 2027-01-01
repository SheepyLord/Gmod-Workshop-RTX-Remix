"""Actor-local landing and contact regressions against the Lua implementation."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest

TESTS = Path(__file__).resolve().parent
FILES = TESTS.parents[1] / 'packages/model-hotloader/mmd_hotloader/lua/mmdhl'
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class LandingTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        harness = (TESTS / 'hotloader_life_harness.lua').read_text(encoding='utf-8')
        extension = (TESTS / 'character_impact.lua').read_text(encoding='utf-8')
        start = 'STUB=arg[3]'
        if harness.count(start) != 1:
            raise AssertionError('Life harness dispatch changed')
        cls.program = harness.replace(start, extension + '\n' + start)

    def run_case(self, name):
        case = 'impact_' + name
        done = subprocess.run([LUAJIT, '-', case, FILES.as_posix(), (TESTS / 'hotloader_life_stub.lua').as_posix()],
                              input=self.program, capture_output=True, text=True, encoding='utf-8',
                              errors='replace', timeout=30)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertIn('PASS ' + case, done.stdout)

    def test_relative_motion_and_curve(self):
        self.run_case('speed')

    def test_grouping_throws_bounces_and_carrier_changes(self):
        self.run_case('episode')

    def test_support_region_and_mortality(self):
        self.run_case('harm')

    def test_source_veto_and_separate_pellets(self):
        self.run_case('veto')

    def test_rejects_manipulation_and_keeps_prop_impacts(self):
        self.run_case('guard')

    def test_twenty_simultaneous_landings(self):
        self.run_case('batch')

    def test_retained_npc_with_active_disabled(self):
        self.run_case('parked')

    def test_one_head_decision_after_a_physical_landing(self):
        self.run_case('head')

    def test_binding_changed_while_active_keeps_the_entity(self):
        self.run_case('rebind')

    def test_local_feedback_follows_only_a_real_handoff(self):
        self.run_case('callbacks')

    def test_released_grips_and_falling_trunk_have_no_stale_owner(self):
        self.run_case('release')

    def test_accepted_landing_precedes_changes_of_owner_or_choice(self):
        self.run_case('admission')

    def test_unconfirmed_or_obsolete_contact_cannot_be_admitted(self):
        self.run_case('admission_guards')

    def test_removed_moving_support_keeps_its_recorded_velocity(self):
        self.run_case('retired_support')

    def test_retired_physics_handles_do_not_hide_valid_contacts(self):
        self.run_case('retired_body')

    def test_snapshot_keeps_the_single_eligible_head_response(self):
        self.run_case('admission_heads')

    def test_rebound_does_not_reuse_motion_from_before_separation(self):
        self.run_case('transfer_stop')

    def test_new_flight_rearms_contact_and_trace_independently(self):
        self.run_case('return_flight')

    def test_snapshot_keeps_stronger_contacts_until_the_original_deadline(self):
        self.run_case('window_copy')

    def test_later_reports_permissions_and_head_decisions(self):
        self.run_case('window_guards')

    def test_new_controller_approves_only_the_unpaid_difference(self):
        self.run_case('window_owner')

    def test_repeat_foot_and_support_after_a_change_of_controller(self):
        self.run_case('window_foot')

    def test_two_proven_flights_inside_one_timer_interval(self):
        self.run_case('window_return')

    def test_first_post_damage_verdict_just_before_a_late_timer(self):
        self.run_case('window_verdict')

    def test_outstanding_winner_gets_one_verdict_before_a_late_timer(self):
        self.run_case('window_peak')

    def test_first_post_damage_verdict_while_still_recoiling(self):
        self.run_case('window_recoil')

    def test_a_late_limb_and_its_verdict_can_arrive_in_either_order(self):
        self.run_case('window_limb_verdict')

    def test_a_return_verdict_can_arrive_before_its_physics_callback(self):
        self.run_case('window_order')

    def test_two_separate_head_contacts_keep_their_order_during_a_copy(self):
        self.run_case('window_heads')

    def test_permission_callback_can_take_a_nested_snapshot(self):
        self.run_case('permission_snapshot')

    def test_permission_callback_cannot_transfer_an_unfinished_landing(self):
        self.run_case('permission_transfer')

    def test_queued_removal_invalidates_carrier_and_owner_permissions(self):
        self.run_case('pending_removal')

    def test_release_settles_head_and_rechecks_grip_and_owner(self):
        self.run_case('release_owner')

    def test_stronger_source_verdict_retains_its_own_feedback(self):
        self.run_case('upgrade_feedback')

    def test_multiple_explicit_verdicts_keep_the_highest_approved_fall(self):
        self.run_case('fall_series')

    def test_overlapping_fall_reports_retain_the_original_attacker(self):
        self.run_case('fall_reports')

    def test_separate_flights_keep_independent_landing_responses(self):
        self.run_case('fall_responses')

    def test_capped_limb_only_joins_the_same_open_support(self):
        self.run_case('capped_limb')

    def test_low_linear_speed_keeps_angular_contact_motion(self):
        self.run_case('rotating_contact')
