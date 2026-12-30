"""RTX Water tells pools from lakes by what a map shows (cl_kinds.lua). See test_rtx_water_kinds.py.md."""
from pathlib import Path
import subprocess
import unittest

from test_rtx_water_quality import LUAJIT, REPO, WATER

HARNESS = Path(__file__).with_name('rtx_water_kinds_harness.lua')


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class WaterKindsTests(unittest.TestCase):
    def run_lua(self, scenario):
        result = subprocess.run([LUAJIT, str(HARNESS), str(WATER), scenario], cwd=REPO, capture_output=True, encoding='utf8', errors='replace', timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout[-500:] + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_pools_lakes_rivers_and_cellars(self):
        self.run_lua('kinds')

    def test_in_doubt_the_water_is_calm(self):
        self.run_lua('unsure')

    def test_the_sea(self):
        self.run_lua('sea')

    def test_which_faces_are_one_body(self):
        self.run_lua('bodies')

    def test_the_players_word_the_maps_and_what_is_kept(self):
        self.run_lua('words')

    def test_the_water_one_looks_at(self):
        self.run_lua('seen')

    def test_the_switch(self):
        self.run_lua('switch')

    def test_the_water_of_the_skybox_is_left_out(self):
        self.run_lua('skybox')

    def test_the_work_is_spread_and_ends(self):
        self.run_lua('spread')

    def test_the_flags_are_the_renderers(self):
        """1 is a pool and 2 a roof, in the Lua and in the renderer's header."""
        lua = (WATER / 'cl_kinds.lua').read_text(encoding='utf-8')
        self.assertIn('local CALM, ROOF = 1, 2', lua)
        patches = ''.join(p.read_text(encoding='utf-8', errors='replace') for p in sorted((REPO / 'runtime/patches').glob('025*.patch')))
        if 'WATER_KIND_CALM' not in patches:
            self.skipTest('the patches in runtime/ do not know kinds yet')
        self.assertIn('+#define WATER_KIND_CALM 1', patches)
        self.assertIn('+#define WATER_KIND_ROOF 2', patches)
        self.assertIn('std::string, kinds, "none"', patches)


if __name__ == '__main__':
    unittest.main()
