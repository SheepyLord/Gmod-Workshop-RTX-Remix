"""ADR 0387: the RTX fixes' ARC9 camo patch under LuaJIT (arc9_camos_harness.lua), one scenario per test."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
SOURCE = REPO / 'packages/fixes/garrysmod/garrysmod/addons/remixbinary/lua/patcher/addons/cl_arc9_camos.lua'
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class ARC9CamoTests(unittest.TestCase):
    def run_case(self, scenario):
        done = subprocess.run([LUAJIT, str(Path(__file__).with_name('arc9_camos_harness.lua')), str(SOURCE), scenario],
                              capture_output=True, text=True, timeout=30)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertIn('PASS ' + scenario, done.stdout)

    def test_without_the_guard_arc9s_camo_draws_a_pass_the_material_was_not_computed_with(self):
        self.run_case('bug')

    def test_the_guard_keeps_the_camos_detail_off_and_computes_the_material_again_once(self):
        self.run_case('guard')

    def test_a_material_computed_while_the_camo_was_set_is_computed_again(self):
        self.run_case('computed-with-camo')

    def test_arc9s_advanced_camo_proxy_too(self):
        self.run_case('advanced')

    def test_materials_loaded_later_copy_the_guarded_template_once(self):
        self.run_case('templates')

    def test_arc9_adding_its_proxies_again(self):
        self.run_case('reload')

    def test_the_settings_turn_it_off_and_on(self):
        self.run_case('switch')

    def test_other_proxies_are_left_alone(self):
        self.run_case('others')

    def test_arc9s_error_goes_on_as_it_was(self):
        self.run_case('error')

    def test_without_arc9_the_patch_waits(self):
        self.run_case('not-ready')


if __name__ == '__main__':
    unittest.main()
