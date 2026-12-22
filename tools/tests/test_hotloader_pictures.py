"""A Model Hotloader character's pictures are loaded before the character stands there (ADR 0460)."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest
REPO = Path(__file__).resolve().parents[2]
LUA = shutil.which('luajit') or str(Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe')
PICTURES = REPO / 'packages/model-hotloader/mmd_hotloader/lua/mmdhl/pictures.lua'


@unittest.skipUnless(Path(LUA).is_file(), 'LuaJIT unavailable')
class PicturesTests(unittest.TestCase):
    def run_lua(self, scenario):
        result = subprocess.run([LUA, str(REPO / 'tools/tests/hotloader_pictures_harness.lua'), str(PICTURES), scenario,
                                 str(PICTURES.with_name('ui.lua'))],
                                capture_output=True, text=True, timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_a_character_comes_when_its_pictures_are_there(self):
        self.run_lua('spawn')

    def test_the_disk_reads_beside_the_game(self):
        self.run_lua('disk')

    def test_the_wait_has_an_end(self):
        self.run_lua('limit')

    def test_a_model_the_player_does_not_have(self):
        self.run_lua('absent')

    def test_a_flood_of_models(self):
        self.run_lua('flood')

    def test_the_librarys_preview(self):
        self.run_lua('preview')

    def test_the_library_window_waits(self):
        self.run_lua('library')

    def test_a_character_of_the_npc_tab(self):
        self.run_lua('npc')


if __name__ == '__main__':
    unittest.main()
