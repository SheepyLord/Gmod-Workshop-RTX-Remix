"""The Motion importer tab and the motion importer's builders under LuaJIT. See test_motion_tab.py.md."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)
TAB = REPO / 'companion/nativeloader/lua/autorun/client/nativeloader_motion_tab.lua'
ADDON = REPO / 'packages/character-motion-importer/mmd_vmd_npc/lua/mmd_vmd_npc'


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class MotionTabTests(unittest.TestCase):
    def run_lua(self, scenario):
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('motion_tab_harness.lua')), scenario,
                                 str(TAB), str(ADDON)], cwd=REPO, capture_output=True,
                                encoding='utf-8', errors='replace', timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_tab_fills_in_when_the_addon_arrives(self):
        # The importer's sections in the desktop importer's order, the library, both windows.
        self.run_lua('late')

    def test_without_file_access_the_importer_explains(self):
        self.run_lua('unavailable')

    def test_floating_windows_and_console_commands(self):
        self.run_lua('windows')

    def test_tab_and_window_share_the_inputs(self):
        self.run_lua('shared')

    def test_addon_without_builders_gets_window_buttons(self):
        self.run_lua('fallback')

    def test_no_tab_on_a_server_that_blocks_client_lua(self):
        # ADR 0365: the module leaves the Character Motion Importer out there, so the tab would stay empty.
        self.run_lua('remote')

    def test_a_failing_builder_is_reported_once_and_offers_the_windows(self):
        self.run_lua('broken')

    def test_the_importer_scales_with_the_screen_like_external_models(self):
        self.run_lua('scale')

    def test_with_gui_scaler_the_tab_opts_out_of_its_second_scaling(self):
        self.run_lua('guiscaler')

    def test_title_and_tooltip_follow_the_language(self):
        self.run_lua('translations')

    def test_a_selection_asks_for_the_built_flags_not_the_details(self):
        # The user's report of 2026-11-14: every click asked for every motion's details and rebuilt the lists.
        self.run_lua('quiet')

    def test_the_tools_motion_list_is_rebuilt_only_when_it_changes(self):
        self.run_lua('tool_list')

    def test_the_debug_windows_timeline(self):
        self.run_lua('timeline')

    def test_the_debug_windows_hide_and_come_back_in_debug_mode(self):
        # The user's request of 2026-11-24 (ADR 0264): hide the motion and camera debug windows, keep debug mode.
        self.run_lua('debug_windows')

    def test_hidden_debug_windows_hide_the_tags_above_the_actors(self):
        # GitHub issue 31 (ADR 0372): the tags above the NPCs, their outlines and the build bar hide with the windows.
        self.run_lua('debug_tags')

    def test_a_dances_music_ends_with_its_dancer(self):
        # The user's report of 2026-11-16: the song came back with an NPC spawned later at the dancer's index.
        self.run_lua('dance_music')

    def test_a_dances_music_stays_where_the_dance_is(self):
        # ADR 0433 (the user's report of 2026-12-20): a hitch left the music ahead of the dance for good.
        self.run_lua('music_resync')

    def test_a_players_own_music_for_a_dance(self):
        # ADR 0434 (the user's request of 2026-12-20): their own music for a dance, on their computer only.
        self.run_lua('own_music')

    def test_the_debug_window_plays_the_dance_from_a_frame(self):
        # ADR 0435 (the user's request of 2026-12-20): start the dance replay at a frame.
        self.run_lua('debug_replay')

    def test_a_players_music_from_the_music_folder(self):
        # ADR 0449 (the user's request of 2026-12-21): music the player puts in data/, chosen in the add-on's window.
        self.run_lua('music_folder')

    # The review of ADR 0449 (2026-12-21), on a mock whose channels hold the file they play and whose file functions take
    # the names the game's do.

    def test_the_music_windows_controls(self):
        # Closing Windows' file dialog left every button off; the reason of a refusal was cut off.
        self.run_lua('music_window')

    def test_the_copies_of_a_players_music(self):
        # A held copy, another dance's copy, a file the player put there, a list that cannot be read.
        self.run_lua('music_copies')

    def test_a_choice_after_the_song_has_ended(self):
        self.run_lua('music_over')

    def test_a_file_that_left_the_music_folder(self):
        self.run_lua('music_left')

    def test_the_names_of_music_files(self):
        # Names as Windows gives them in any code page, two dots, files the game cannot play or that are still written.
        self.run_lua('music_names')

    def test_the_actors_tags_are_drawn_on_the_screen(self):
        # The lead's finding of 2026-12-20: drawn in the world, a tag's corner texture ended path tracing for the frame.
        self.run_lua('actor_tags')


if __name__ == '__main__':
    unittest.main()
