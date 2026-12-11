"""The main menu's note asking a Steam account that does not subscribe to NikNaks to subscribe (LuaJIT harness)."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
SCRIPT = REPO / 'companion/nativeloader/lua/nativeloader/menu/niknaks_note.lua'
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


class NikNaksNoteSourceTests(unittest.TestCase):
    def test_it_runs_only_in_the_menu_realm_and_once(self):
        text = SCRIPT.read_text(encoding='utf-8')
        first = next(line for line in text.splitlines() if line.strip() and not line.startswith('--'))
        self.assertEqual(first, 'if not MENU_DLL or NativeLoaderNikNaksNote then return end')

    def test_it_names_niknaks_workshop_item(self):
        text = SCRIPT.read_text(encoding='utf-8')
        self.assertIn('local ITEM = "2861839844"', text)
        self.assertIn('https://steamcommunity.com/sharedfiles/filedetails/?id=', text)

    def test_the_guard_knows_the_file_as_the_packages_own(self):
        guard = (REPO / 'companion/nativeloader/lua/autorun/_nativeloader_guard.lua').read_text(encoding='utf-8')
        self.assertIn('lua/nativeloader/menu/niknaks_note.lua', guard.splitlines())


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class NikNaksNoteTests(unittest.TestCase):
    def run_case(self, scenario):
        done = subprocess.run([LUAJIT, str(Path(__file__).with_name('niknaks_note_harness.lua')), str(REPO), scenario],
                              capture_output=True, text=True, timeout=20)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertIn('PASS ' + scenario, done.stdout)

    def test_the_note_for_an_account_that_does_not_subscribe(self):
        self.run_case('shows')

    def test_nothing_while_the_list_is_empty_and_the_looks_end(self):
        self.run_case('waits-for-the-list')

    def test_nothing_while_the_list_still_grows(self):
        self.run_case('growing-list')

    def test_two_looks_a_second_apart_decide_nothing(self):
        self.run_case('hook-burst')

    def test_nothing_for_a_subscribed_account(self):
        self.run_case('subscribed')

    def test_steamworks_is_subscribed_is_a_second_opinion(self):
        self.run_case('steam-says-subscribed')

    def test_never_over_a_game_or_a_load(self):
        self.run_case('game-and-loading')

    def test_it_waits_while_the_pbr_note_is_shown(self):
        self.run_case('pbr-note')

    def test_ten_seconds_on_screen_and_the_pointer_stops_the_time(self):
        self.run_case('ten-seconds')

    def test_hide_lasts_until_the_next_start(self):
        self.run_case('hide')

    def test_dont_show_again_is_kept_at_the_next_start(self):
        self.run_case('never')

    def test_reset_forgets_hide_and_dont_show_again(self):
        self.run_case('reset')

    def test_the_item_opens_through_gui_openurl(self):
        self.run_case('open')

    def test_a_later_subscription_closes_it(self):
        self.run_case('later-subscription')

    def test_a_subscription_after_open_is_seen_without_a_hook(self):
        self.run_case('open-then-subscribe')

    def test_in_the_players_language(self):
        self.run_case('french')

    def test_a_failed_build_is_said_once(self):
        self.run_case('build-fails')

    def test_a_second_run_changes_nothing(self):
        self.run_case('once')

    def test_nothing_outside_the_menu_realm(self):
        self.run_case('not-menu')


if __name__ == '__main__':
    unittest.main()
