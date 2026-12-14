"""GitHub issue 32 (ADR 0374): RTX Water's simulation quality. See test_rtx_water_quality.py.md."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
WATER = REPO / 'packages/fixes/garrysmod/garrysmod/addons/rtx_water/lua/rtx_water'
PINS = json.loads((REPO / 'tools/ci/pins.json').read_text(encoding='utf-8'))
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class WaterQualityTests(unittest.TestCase):
    def run_lua(self, scenario):
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('rtx_water_quality_harness.lua')), str(WATER),
                                 scenario], cwd=REPO, capture_output=True, encoding='utf8', errors='replace', timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_the_defaults_are_high_and_sixty_updates_a_second(self):
        self.run_lua('defaults')

    def test_a_game_that_kept_the_old_defaults_moves_once(self):
        self.run_lua('old_defaults')

    def test_a_players_own_choice_stays(self):
        self.run_lua('chosen')

    def test_ultra_draws_between_the_nodes_at_120_steps_every_frame(self):
        # PoC run 07: a budget over the core's 150,000 had the whole update refused.
        self.run_lua('ultra')

    def test_ultra_never_asks_an_older_core_for_what_it_cannot_do(self):
        self.run_lua('ultra_old_core')

    def test_high_updates_sixty_times_a_second_at_144_frames(self):
        # The rate restarted from the frame that updated: 60 a second gave 48 at 144 frames a second.
        self.run_lua('high')

    def test_the_lua_path_has_an_ultra_too(self):
        self.run_lua('lua_path')


class WaterQualityRecordTests(unittest.TestCase):
    def test_the_fine_detail_patch_is_built_into_both_modules(self):
        patch = 'packages/fixes/licenses/oversized-skinning/rtxwater/rtxwater-fine-detail.patch'
        # the third of the core's patches (ADR 0396's large-water patch follows it)
        self.assertEqual(PINS['fixes']['rtxwater_patches'][2], patch)
        self.assertTrue((REPO / patch).is_file())
        builds = json.loads((REPO / 'packages/fixes/licenses/oversized-skinning/rtxwater/engine-lines/builds.json')
                            .read_text(encoding='utf-8'))
        for line in ('x86-64', 'classic'):
            with self.subTest(line=line):
                self.assertEqual(builds['delivery'][line]['patches'], PINS['fixes']['rtxwater_patches'])
                self.assertEqual(builds['delivery'][line]['patched_tree'], PINS['fixes']['rtxwater_tree'])

    def test_the_menu_offers_ultra(self):
        menu = (WATER / 'cl_menu.lua').read_text(encoding='utf-8')
        self.assertIn('{ NL("Ultra"), "4" }', menu)
        self.assertIn('NL("Simulation quality"), "rtx_water_interaction_quality"', menu)


if __name__ == '__main__':
    unittest.main()
