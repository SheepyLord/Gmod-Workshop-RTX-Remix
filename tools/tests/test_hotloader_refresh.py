"""Replay a full client update using the real carrier, attachment and renderer hooks."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest


TESTS = Path(__file__).resolve().parent
LUA = TESTS.parents[1] / 'packages/model-hotloader/mmd_hotloader/lua/mmdhl'
JIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


@unittest.skipUnless(JIT, 'LuaJIT is unavailable')
class RefreshTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        source = (TESTS / 'hotloader_idle_frames_harness.lua').read_text(encoding='utf-8')
        start = "if scenario=='identity' or scenario=='server_identity' then"
        if source.count(start) != 1:
            raise AssertionError('idle fixture dispatch changed')
        cls.program = source.split(start)[0] + (TESTS / 'hotloader_refresh.lua').read_text(encoding='utf-8')

    def play(self, scenario):
        result = subprocess.run([JIT, '-', scenario, LUA.as_posix()], text=True, input=self.program,
                                capture_output=True, encoding='utf-8', errors='replace', timeout=25)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_two_round_trips_keep_the_world_and_proxy(self):
        self.play('refresh')

    def test_lost_owner_and_cleanup_destroy_exactly_once(self):
        self.play('removed')

    def test_identity_changes_cannot_borrow_a_previous_world(self):
        self.play('binding')

    def test_a_transfer_retires_the_old_cleanup(self):
        self.play('handoff')

    def test_replacement_cannot_lose_its_shadow(self):
        self.play('replaced')

    def test_new_shadow_retires_the_old_renderable_before_its_callback(self):
        self.play('late_shadow')

    def test_a_dormant_carrier_keeps_its_ordinary_deadline(self):
        self.play('away')

    def test_removal_without_a_lua_entity_table(self):
        self.play('lost_table')

    def test_invalid_owner_cannot_reuse_a_destroyed_handle(self):
        self.play('invalid_return')

    def test_retained_fields_after_timeout_do_not_reach_native_code(self):
        self.play('expired_return')

    def test_retiring_an_invalid_owner_leaves_reassigned_fields_alone(self):
        self.play('replacement_fields')

    def test_same_frame_asset_and_rig_changes_precede_transfer(self):
        self.play('same_frame')

    def test_think_before_the_render_boundary_drops_a_replaced_world(self):
        self.play('think_first')

    def test_a_draw_before_the_render_boundary_drops_a_replaced_world(self):
        self.play('draw_first')

    def test_a_record_made_anew_keeps_the_proxy_in_use(self):
        self.play('readopted_proxy')

    def test_a_transfer_leaves_no_proxy_behind(self):
        self.play('transferred_proxy')

    def test_a_new_npc_on_a_used_slot_takes_no_living_world(self):
        self.play('reused_npc')

    def test_a_new_body_or_corpse_on_a_hidden_slot_is_drawn(self):
        self.play('reused_body')


if __name__ == '__main__':
    unittest.main()
