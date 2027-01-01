"""Life and Active use their ordinary harnesses for the reversible-state fixtures."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest


TESTS = Path(__file__).resolve().parent
FILES = TESTS.parents[1] / 'packages/model-hotloader/mmd_hotloader/lua/mmdhl'
JIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


@unittest.skipUnless(JIT, 'LuaJIT is not installed')
class CharacterStateTests(unittest.TestCase):
    def play(self, name, actor='life', *, landing=False):
        harness = (TESTS / f'hotloader_{actor}_harness.lua').read_text(encoding='utf-8')
        extra = (TESTS / f'character_state_{actor}.lua').read_text(encoding='utf-8')
        if landing:
            extra = (TESTS / 'character_impact.lua').read_text(encoding='utf-8') + '\n' + extra
        dispatch = 'STUB=arg[3]' if actor == 'life' else 'local run=scenarios[scenario]'
        self.assertEqual(harness.count(dispatch), 1)
        program = harness.replace(dispatch, extra + '\n' + dispatch)
        result = subprocess.run([JIT, '-', name, FILES.as_posix(), (TESTS / 'hotloader_life_stub.lua').as_posix()],
                                input=program, text=True, encoding='utf-8', errors='replace',
                                capture_output=True, timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + name, result.stdout)
        return result.stdout

    def test_menu_stale_click_role_and_authority(self):
        self.play('bound_actions')

    def test_pending_damage_cannot_carry_an_old_permission_into_a_state_change(self):
        self.play('settlement_authority')

    def test_a_state_change_cannot_cancel_an_accepted_injury_cue(self):
        self.play('settlement_cue')

    def test_a_loose_grip_or_rest_choice_preserves_the_head_decision(self):
        self.play('settlement_head', landing=True)

    def test_a_damage_callback_can_replace_a_grip_or_its_actor(self):
        self.play('settlement_grip', landing=True)

    def test_a_nested_snapshot_cannot_consume_pending_fall_feedback(self):
        self.play('settlement_snapshot', landing=True)

    def test_increasing_reports_share_one_landing_and_witness_response(self):
        self.play('settlement_reports', landing=True)

    def test_angular_contact_reaches_life_without_body_audio(self):
        self.play('settlement_spin', landing=True)

    def test_controller_rechecks_player_and_actor_after_damage_callbacks(self):
        self.play('takeover_authority', 'active')

    def test_sleep_and_passive_are_reversible_without_a_heal(self):
        self.play('explicit_rest')

    def test_a_loose_grip_cannot_fight_the_selected_chain(self):
        self.play('loose_grip')

    def test_a_missing_anatomy_tracker_cannot_reserve_motion(self):
        self.play('release_without_driver')

    def test_only_an_independent_body_can_be_ended(self):
        self.play('linked_actor')

    def test_save_copy_switch_and_new_binding(self):
        self.play('rest_copy')

    def test_a_drowned_character_is_restored_unconscious_with_her_carrier(self):
        self.play('drowned_copy')

    def test_accepted_head_decisions_have_their_own_stream(self):
        print(self.play('head_decision').strip())

    def test_hit_groups_and_minimum_damage_belong_to_one_offer(self):
        self.play('head_ownership')

    def test_an_accepted_injury_keeps_its_health_owner_during_takeover(self):
        self.play('handoff_damage')
        self.play('takeover_gate', 'active')

    def test_ache_and_posture_use_elapsed_time(self):
        self.play('discomfort')

    def test_holding_a_carrier_needs_no_balancing_slot(self):
        self.play('held_carrier', 'active')

    def test_disabling_the_engine_preserves_a_held_npc_and_its_death_path(self):
        self.play('resting_switch', 'active')

    def test_accepted_hit_forwarding_veto_and_removal(self):
        self.play('resting_damage', 'active')

    def test_faint_keeps_the_beam_pivot_in_both_drive_modes(self):
        self.play('resting_grip', 'active')

    def test_parked_wake_respects_a_pin_and_absent_support(self):
        self.play('parked_recovery', 'active')

    def test_a_hit_on_the_way_up_counts_while_the_engine_is_off(self):
        self.play('parked_hit', 'active')

    def test_switching_on_again_keeps_one_owner_and_the_waiting_hooks(self):
        self.play('parked_switch', 'active')

    def test_wake_refuses_the_passive_the_spent_and_the_removed(self):
        self.play('wake_refusals', 'active')

    def test_a_retired_physics_handle_does_not_stop_a_hit(self):
        self.play('retired_handle', 'active')

    def test_saved_health_waits_for_the_character(self):
        self.play('controller_order', 'active')

    def test_put_down_after_ending_a_held_body_releases_the_carrier(self):
        self.play('held_end', 'active')

    def test_assisted_turn_has_no_landing(self):
        self.play('still_turn', 'active')

    def test_head_group_crosses_the_three_engine_damage_wrappers(self):
        self.play('callback_ownership')

    def test_accepted_selection_outlives_older_visual_events(self):
        self.play('late_state')

    def test_put_down_preserves_health_and_current_host_scale(self):
        self.play('controller_health', 'active')

    def test_active_health_copies_are_bound_and_independent(self):
        self.play('controller_copy', 'active')

    def test_active_only_revival_and_held_death(self):
        self.play('controller_dormant', 'active')

    def test_one_owner_for_controller_damage_death_and_restoration(self):
        self.play('controller_owner')
        self.play('controller_terminal')

    def test_held_terminal_body_survives_layer_and_class_switches(self):
        self.play('held_terminal_return')

    def test_only_listeners_that_requested_episode_ids_receive_them(self):
        self.play('event_peer')

    def test_unsent_cues_belong_to_the_actor_that_queued_them(self):
        self.play('withdrawn_events')

    def test_accepted_injury_precedes_switch_and_copy(self):
        self.play('accepted_boundary')

    def test_a_fatal_hit_cannot_be_undone_by_restarting_life_during_a_grip(self):
        self.play('held_mortal_return')


if __name__ == '__main__':
    unittest.main()
