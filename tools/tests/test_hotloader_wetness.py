"""How the player's settings for wet things reach the Model Hotloader's characters. See test_hotloader_wetness.py.md."""
from pathlib import Path
import subprocess
import unittest

from test_rtx_water_quality import LUAJIT, REPO

MMDHL = REPO / 'packages/model-hotloader/mmd_hotloader/lua/mmdhl'


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class HotloaderWetnessTests(unittest.TestCase):
    def run_lua(self, scenario):
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('hotloader_wetness_harness.lua')), str(MMDHL), scenario],
                                cwd=REPO, capture_output=True, encoding='utf8', errors='replace', timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_the_module_is_told_once_and_at_each_change(self):
        self.run_lua('told')

    def test_off_asks_nothing_of_the_water(self):
        self.run_lua('off')

    def test_an_older_module_is_dried_by_hand(self):
        self.run_lua('older')

    def test_without_rtx_water_as_made(self):
        self.run_lua('alone')

    def test_a_splash_and_the_rain_reach_her(self):
        self.run_lua('touch')

    def test_a_module_without_water(self):
        self.run_lua('none')


if __name__ == '__main__':
    unittest.main()
