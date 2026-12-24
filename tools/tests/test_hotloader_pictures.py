"""A Model Hotloader character's pictures are loaded before the character stands there (ADR 0460)."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest
REPO = Path(__file__).resolve().parents[2]
LUA = shutil.which('luajit') or str(Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe')
PICTURES = REPO / 'packages/model-hotloader/mmd_hotloader/lua/mmdhl/pictures.lua'


class NativeCollectionTests(unittest.TestCase):
    def test_pending_model_cleanup_runs_in_the_runtime_that_owns_the_workers(self):
        native = REPO / 'packages/model-hotloader/source/mmdhl/native'
        module = (native / 'module.cpp').read_text(encoding='utf8')
        collect = module.split('FUNCTION(CollectAssetLoad)', 1)[1].split('END_FUNCTION', 1)[0]
        self.assertIn('REGISTER(CollectAssetLoad)', module)
        self.assertIn('wait_for(std::chrono::seconds(0))', collect)
        self.assertIn('retireModel(pending.get())', collect)
        self.assertNotIn('enqueueBackground', collect)
        assets = (native / 'assets.cpp').read_text(encoding='utf8')
        for name in ('retireModel', 'trimModels'):
            body = assets.split('void ' + name + '(', 1)[1].split('\n}', 1)[0]
            self.assertIn('enqueueBackground', body, name)
        cmake = (native.parent / 'CMakeLists.txt').read_text(encoding='utf8')
        runtime = cmake.split('add_library(mmd_runtime SHARED', 1)[1].split(')', 1)[0]
        self.assertIn('native/assets.cpp', runtime)
        self.assertIn('native/jobs.cpp', runtime)


@unittest.skipUnless(Path(LUA).is_file(), 'LuaJIT unavailable')
class PicturesTests(unittest.TestCase):
    def run_lua(self, scenario, *more):
        result = subprocess.run([LUA, str(REPO / 'tools/tests/hotloader_pictures_harness.lua'), str(PICTURES), scenario,
                                 str(PICTURES.with_name('ui.lua')), *more],
                                capture_output=True, text=True, timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_a_character_comes_when_its_pictures_are_there(self):
        self.run_lua('spawn')

    def test_the_disk_reads_beside_the_game(self):
        self.run_lua('disk')

    def test_an_existing_archive_is_read_during_the_fit_for_a_spawn(self):
        self.run_lua('overlap')

    def test_the_natives_give_the_pictures_in_strips(self):
        self.run_lua('feed')

    def test_every_question_is_answered_whatever_happens(self):
        for seed in range(1, 9):
            with self.subTest(seed=seed):
                self.run_lua('random', str(seed))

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

    def test_abandoned_previews(self):
        self.run_lua('discard')

    def test_abandoned_previews_with_older_natives(self):
        self.run_lua('legacy')

    def test_a_character_of_the_npc_tab(self):
        self.run_lua('npc')


if __name__ == '__main__':
    unittest.main()
