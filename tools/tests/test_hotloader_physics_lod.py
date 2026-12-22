"""The Model Hotloader reads a character's bones for its physics level only where the level depends on them."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest
REPO = Path(__file__).resolve().parents[2]
LUA = shutil.which('luajit') or str(Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe')


@unittest.skipUnless(Path(LUA).is_file(), 'LuaJIT unavailable')
class PhysicsLodTests(unittest.TestCase):
    def test_every_scenario(self):
        for scenario in ('near', 'far', 'leaving', 'held', 'hidden', 'off'):
            with self.subTest(scenario):
                result = subprocess.run([LUA, str(REPO / 'tools/tests/hotloader_physics_lod_harness.lua'),
                                         str(REPO / 'packages/model-hotloader/mmd_hotloader/lua/mmdhl/physics_lod.lua'),
                                         scenario], capture_output=True, text=True, timeout=60)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertIn('PASS ' + scenario, result.stdout)


if __name__ == '__main__':
    unittest.main()
