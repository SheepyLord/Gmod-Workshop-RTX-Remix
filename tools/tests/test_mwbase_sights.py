"""ADR 0439 (GitHub issue 43): the RTX fixes' MW Base patch under LuaJIT (mwbase_sights_harness.lua), one scenario a test."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
PATCHER = REPO / 'packages/fixes/garrysmod/garrysmod/addons/remixbinary/lua/patcher'
SOURCE = PATCHER / 'addons/cl_mwbase.lua'
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class MWBaseSightsTests(unittest.TestCase):
    def run_case(self, scenario):
        done = subprocess.run([LUAJIT, str(Path(__file__).with_name('mwbase_sights_harness.lua')), str(SOURCE),
                               str(PATCHER), scenario], capture_output=True, text=True, timeout=30)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertIn('PASS ' + scenario, done.stdout)

    def test_without_the_patch_the_scope_hide_model_and_reticle_go_to_the_path_tracer(self):
        self.run_case('bug')

    def test_an_optic_looked_through_has_a_window_and_its_lens_and_reticle_after_the_image(self):
        self.run_case('optic')

    def test_the_windows_camera_starts_past_the_guns_front(self):
        self.run_case('ahead')

    def test_an_optic_at_the_hip_is_drawn_as_mw_base_draws_it(self):
        self.run_case('hip')

    def test_a_reticle_sights_model_is_traced_and_its_reticle_drawn_after_the_image(self):
        self.run_case('reticle')

    def test_a_thermal_scopes_picture_after_the_image_inside_the_outline(self):
        self.run_case('thermal')

    def test_mw_bases_view_model_drawn_again_inside_the_thermal_picture_draws_nothing(self):
        self.run_case('nested')

    def test_a_hybrid_through_its_scope_and_through_its_red_dot(self):
        self.run_case('hybrid')

    def test_without_remixconfig_no_window_and_the_reticle_still_drawn(self):
        self.run_case('no-runtime')

    def test_attachments_made_before_the_patch_and_after_a_reload_are_wrapped_once(self):
        self.run_case('instances')

    def test_the_settings_turn_it_off_and_on(self):
        self.run_case('switch')

    def test_one_draw_a_frame_and_none_inside_a_render_targets_view(self):
        self.run_case('frames')

    def test_the_companions_window_closes_before_the_read(self):
        self.run_case('companion')

    def test_the_view_blur_does_nothing_in_rtx_sessions(self):
        self.run_case('blur')

    def test_mw_bases_error_goes_on_with_its_hide_model_and_thermal_picture_put_back(self):
        self.run_case('error')

    def test_the_customization_view_is_drawn_as_in_play(self):
        self.run_case('customization')

    def test_without_mw_base_the_patch_waits(self):
        self.run_case('not-ready')


if __name__ == '__main__':
    unittest.main()
