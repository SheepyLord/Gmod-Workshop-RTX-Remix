"""The RTX fixes' check for textures of a single colour does not read files it does not want."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest
REPO = Path(__file__).resolve().parents[2]
LUA = shutil.which('luajit') or str(Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe')
SCRIPT = REPO / 'packages/fixes/garrysmod/garrysmod/addons/remixbinary/lua/remixlua/cl/cl_fix_solid_color_materials.lua'


@unittest.skipUnless(Path(LUA).is_file(), 'LuaJIT unavailable')
class SolidColorTests(unittest.TestCase):
    def test_large_textures_are_answered_without_their_file(self):
        result = subprocess.run([LUA, str(REPO / 'tools/tests/solid_color_harness.lua'), str(SCRIPT)], capture_output=True, text=True, timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS', result.stdout)


if __name__ == '__main__':
    unittest.main()
