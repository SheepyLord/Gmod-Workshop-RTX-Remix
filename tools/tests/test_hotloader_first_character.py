"""What only the first Model Hotloader character of a map costs is done while the map loads."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest
REPO = Path(__file__).resolve().parents[2]
LUA = shutil.which('luajit') or str(Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe')
LUA_FILES = REPO / 'packages/model-hotloader/mmd_hotloader/lua/mmdhl'


@unittest.skipUnless(Path(LUA).is_file(), 'LuaJIT unavailable')
class FirstCharacterTests(unittest.TestCase):
    def test_first_character(self):
        result = subprocess.run([LUA, str(REPO / 'tools/tests/hotloader_first_character_harness.lua'),
                                 str(LUA_FILES / 'native_render.lua'), str(LUA_FILES / 'actors.lua')],
                                capture_output=True, text=True, timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS', result.stdout)


if __name__ == '__main__':
    unittest.main()
