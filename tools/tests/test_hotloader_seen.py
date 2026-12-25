"""Nobody alive is ever invisible: the server's part of the Model Hotloader's seen.lua."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest
REPO = Path(__file__).resolve().parents[2]
LUA = shutil.which('luajit') or str(Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe')


@unittest.skipUnless(Path(LUA).is_file(), 'LuaJIT unavailable')
class SeenTests(unittest.TestCase):
    def run_lua(self, scenario):
        result = subprocess.run([LUA, str(REPO / 'tools/tests/hotloader_seen_harness.lua'), scenario,
                                 str(REPO / 'packages/model-hotloader/mmd_hotloader/lua/mmdhl')], capture_output=True, text=True, timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_a_spawn_waits_until_it_is_drawn(self):
        self.run_lua('hold')

    def test_it_does_not_wait_for_ever(self):
        self.run_lua('no_answer')

    def test_a_guest_who_cannot_answer_is_not_waited_for(self):
        self.run_lua('guest_without_it')

    def test_who_does_not_wait(self):
        self.run_lua('who_does_not_wait')

    def test_nobody_stays_hidden_for_a_body_that_is_gone(self):
        self.run_lua('hidden_for_nobody')

    def test_a_quick_load_leaves_nobody_hidden_for_a_body(self):
        # The game's own F7 and F8: it stores an NPC that waits for its body, and the body, as they are (ADR 0578).
        self.run_lua('after_a_quick_load')

    def test_nobody_is_left_in_a_wall_or_under_the_floor(self):
        self.run_lua('buried')

    def test_on_stairs_and_hills_it_stays_where_it_was_put(self):
        self.run_lua('stairs_and_hills')

    def test_scenes_and_orders_are_kept(self):
        self.run_lua('scripts_and_orders')

    def test_nothing_runs_with_nobody_to_look_after(self):
        self.run_lua('at_rest')

    def test_both_realms_load_it_before_the_worlds(self):
        autorun = (REPO / 'packages/model-hotloader/mmd_hotloader/lua/autorun/mmdhl.lua').read_text(encoding='utf-8')
        self.assertIn("AddCSLuaFile('mmdhl/seen.lua')", autorun)
        self.assertLess(autorun.index("\ninclude('mmdhl/seen.lua')"), autorun.index("include('mmdhl/instances.lua')"))


if __name__ == '__main__':
    unittest.main()
