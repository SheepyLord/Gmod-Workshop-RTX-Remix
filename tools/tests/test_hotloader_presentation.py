"""A Model Hotloader character that comes into view writes its rig and decodes its model's description only once."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest
REPO = Path(__file__).resolve().parents[2]
LUA = shutil.which('luajit') or str(Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe')


@unittest.skipUnless(Path(LUA).is_file(), 'LuaJIT unavailable')
class PresentationTests(unittest.TestCase):
    def test_texts_are_made_once(self):
        result = subprocess.run([LUA, str(REPO / 'tools/tests/hotloader_presentation_harness.lua'),
                                 str(REPO / 'packages/model-hotloader/mmd_hotloader/lua/mmdhl/instances.lua')],
                                capture_output=True, text=True, timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS presentation', result.stdout)


if __name__ == '__main__':
    unittest.main()
