"""Face Poser and the Model Hotloader's life layer, including both network directions."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest


REPO = Path(__file__).resolve().parents[2]
TOOL = REPO / 'packages/model-hotloader/mmd_hotloader/lua/mmdhl/faceposer.lua'
HARNESS = Path(__file__).with_name('hotloader_faceposer_harness.lua')
LOCAL_LUAJIT = Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
LUAJIT = shutil.which('luajit') or (str(LOCAL_LUAJIT) if LOCAL_LUAJIT.is_file() else None)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class FacePoserTests(unittest.TestCase):
    def scenario(self, name):
        result = subprocess.run([LUAJIT, HARNESS, TOOL, name], cwd=REPO, capture_output=True,
                                encoding='utf-8', errors='replace', timeout=10)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + name, result.stdout)

    def test_living_npc_and_ragdoll_in_both_realms(self):
        self.scenario('snapshot')

    def test_only_the_automatic_face_pauses_while_editing(self):
        self.scenario('mask')

    def test_a_late_stock_slider_cannot_replace_a_live_channel(self):
        self.scenario('lateSliders')

    def test_native_sliders_and_named_overflow(self):
        self.scenario('copy')

    def test_malformed_requests_are_atomic(self):
        self.scenario('invalid')

    def test_delayed_selections_reloads_and_duplicate_replies(self):
        self.scenario('stale')

    def test_replayed_clicks_and_reused_panel(self):
        self.scenario('replay')

    def test_flex_scale_and_actor_handover(self):
        self.scenario('transfer')

    def test_largest_snapshot_and_invalid_baseline(self):
        self.scenario('limits')

    def test_older_native_modules_and_ordinary_morphs(self):
        self.scenario('fallback')


if __name__ == '__main__':
    unittest.main()
