"""The Model Hotloader's adapters around the entity's bone functions ask an entity for its class once a frame."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest
REPO = Path(__file__).resolve().parents[2]
LUA = shutil.which('luajit') or str(Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe')


@unittest.skipUnless(Path(LUA).is_file(), 'LuaJIT unavailable')
class EntityAdapterTests(unittest.TestCase):
    def test_an_entity_is_asked_for_its_class_once_a_frame(self):
        result = subprocess.run([LUA, str(REPO / 'tools/tests/hotloader_entity_adapters_harness.lua'),
                                 str(REPO / 'packages/model-hotloader/mmd_hotloader/lua/autorun/mmdhl.lua')],
                                capture_output=True, text=True, timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS', result.stdout)


if __name__ == '__main__':
    unittest.main()
