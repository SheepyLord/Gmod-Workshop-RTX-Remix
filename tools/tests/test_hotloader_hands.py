"""Physical fingers for Model Hotloader ragdolls (hands.lua; docs/handover/physical-fingers-plan.md). Runs
hotloader_hands_harness.lua under LuaJIT. See test_hotloader_hands.py.md."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
LUA = REPO / 'packages/model-hotloader/mmd_hotloader/lua/mmdhl'
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class HandsTests(unittest.TestCase):
    def run_lua(self, scenario):
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('hotloader_hands_harness.lua')), scenario,
                                 str(LUA)], cwd=REPO, capture_output=True, encoding='utf-8', errors='replace', timeout=120)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)
        return result.stdout

    def test_nothing_runs_while_off(self):
        self.run_lua('off')

    def test_the_nearest_ragdolls_within_the_range(self):
        self.run_lua('nearest')

    def test_the_dynamic_active_ragdolls_hand_states(self):
        self.run_lua('modes')

    def test_a_refused_ragdoll_and_a_new_instance(self):
        self.run_lua('refused')

    def test_meshes_read_one_at_a_time(self):
        self.run_lua('meshes')

    def test_what_a_hand_may_rest_on(self):
        self.run_lua('report')

    def test_palm_sized_hands_at_spawn(self):
        self.run_lua('spawn')


if __name__ == '__main__':
    unittest.main()
