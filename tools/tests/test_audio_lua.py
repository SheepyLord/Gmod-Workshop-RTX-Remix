"""The Lua side of the 3D audio: how it feeds the module, and what it does when the module, the engine or the map is not there."""
import os
import shutil
import subprocess
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
LUAJIT = shutil.which('luajit') or str(Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe')


class AudioLua(unittest.TestCase):
    @unittest.skipUnless(Path(LUAJIT).exists(), 'LuaJIT is not installed')
    def test_scenarios(self):
        for scenario in ('on', 'off', 'missing', 'unknown engine', 'no map',
                         'listen', 'matching guest', 'verified only', 'old sender', 'listen missing', 'older host'):
            with self.subTest(scenario):
                run = subprocess.run([LUAJIT, str(Path(__file__).with_name('audio_lua_harness.lua')),
                                      str(REPO / 'companion/nativeloader/lua/nativeloader/audio.lua'), scenario,
                                      str(REPO / 'companion/nativeloader/lua')], capture_output=True, text=True, timeout=30)
                self.assertEqual((run.returncode, run.stdout.strip()), (0, 'ok ' + scenario), run.stderr)


if __name__ == '__main__':
    unittest.main()
