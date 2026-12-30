"""An add-on of the package runs once in a guest's game, not beside the copy that the server sent (ADR 0584)."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest
REPO = Path(__file__).resolve().parents[2]
LUA = shutil.which('luajit') or str(Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe')
ADDONS = {'NLGlass': 'glass/addon/lua/autorun/nlglass.lua', 'RTXFluid': 'fluid/addon/lua/autorun/nlfluid.lua', 'NLSounds': 'packages/sounds/nlsounds/lua/autorun/nlsounds.lua',
          'RTXWater': 'packages/fixes/garrysmod/garrysmod/addons/rtx_water/lua/autorun/rtx_water.lua'}


@unittest.skipUnless(Path(LUA).is_file(), 'LuaJIT unavailable')
class SecondCopyTests(unittest.TestCase):
    def test_a_second_copy_stands_down(self):
        for name, path in ADDONS.items():
            with self.subTest(name):
                result = subprocess.run([LUA, str(REPO / 'tools/tests/second_copy_harness.lua'), str(REPO / path), name],
                                        capture_output=True, text=True, timeout=60)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertIn('PASS ' + name, result.stdout)


if __name__ == '__main__':
    unittest.main()
