"""What a guest of a server fetches of its characters, and what that costs the server (ADR 0584)."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest
REPO = Path(__file__).resolve().parents[2]
LUA = shutil.which('luajit') or str(Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe')
FOLDER = REPO / 'packages/model-hotloader/mmd_hotloader/lua/mmdhl'


@unittest.skipUnless(Path(LUA).is_file(), 'LuaJIT unavailable')
class SharingTests(unittest.TestCase):
    def run_lua(self, scenario):
        result = subprocess.run([LUA, str(REPO / 'tools/tests/hotloader_sharing_harness.lua'), str(FOLDER), scenario],
                                capture_output=True, text=True, timeout=120)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_the_server_reads_no_archive_for_a_guest(self):
        self.run_lua('fetched_whole')

    def test_who_cannot_make_the_archive_gets_it(self):
        self.run_lua('archive_not_made')

    def test_the_archive_is_read_once_whoever_asks(self):
        self.run_lua('archive_asked_for_again_and_again')

    def test_whom_a_menu_shows_comes_first(self):
        self.run_lua('shown_in_a_menu')

    def test_a_slow_computer_makes_the_archive_once(self):
        self.run_lua('slow_build')

    def test_who_joins_is_told_in_portions(self):
        self.run_lua('told_in_portions')

    def test_the_nearest_comes_first(self):
        self.run_lua('nearest_first')

    def test_nobody_is_fetched_who_is_gone_again(self):
        self.run_lua('gone_again')

    def test_a_refusal_is_not_asked_about_all_the_time(self):
        self.run_lua('refused')

    def test_cancel_holds(self):
        self.run_lua('cancelled')

    def test_a_withdrawn_character_is_let_go(self):
        self.run_lua('withdrawn')

    def test_a_guest_who_leaves_in_the_middle(self):
        self.run_lua('left_in_the_middle')

    def test_what_is_here_already_is_read_over_several_frames(self):
        self.run_lua('a_share_of_a_frame')


if __name__ == '__main__':
    unittest.main()
