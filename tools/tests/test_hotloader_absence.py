"""A Model Hotloader character out of the player's sight keeps its world for a while (ADR 0460)."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest
REPO = Path(__file__).resolve().parents[2]
LUA = shutil.which('luajit') or str(Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe')
FOLDER = REPO / 'packages/model-hotloader/mmd_hotloader/lua/mmdhl'


@unittest.skipUnless(Path(LUA).is_file(), 'LuaJIT unavailable')
class AbsenceTests(unittest.TestCase):
    def test_a_corner_does_not_make_a_character_again(self):
        result = subprocess.run([LUA, str(REPO / 'tools/tests/hotloader_absence_harness.lua'), str(FOLDER / 'carrier.lua'),
                                 str(FOLDER / 'instances.lua')], capture_output=True, text=True, timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS absence', result.stdout)


if __name__ == '__main__':
    unittest.main()
