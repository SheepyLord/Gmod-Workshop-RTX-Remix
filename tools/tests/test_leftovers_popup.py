"""ADR 0235, ADR 0459: the window that tells a player RTX Remix is left in the game without its loader, or without one
of the loader's two files (LuaJIT harness over the companion's real client autorun and window module)."""
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import unittest

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'tools'))
import companion_i18n  # noqa: E402

HARNESS = Path(__file__).with_name('leftovers_popup_harness.lua')
POPUP = REPO / 'companion/nativeloader/lua/autorun/client/nativeloader_leftovers_popup.lua'
WINDOW = REPO / 'companion/nativeloader/lua/nativeloader/leftovers_window.lua'
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


class LeftoversPopupSourceTests(unittest.TestCase):
    def test_it_returns_in_an_rtx_start_and_with_the_loader_before_anything_else(self):
        text = POPUP.read_text(encoding='utf-8')
        code = [line.strip() for line in text.splitlines() if line.strip() and not line.strip().startswith('--')]
        self.assertEqual(code[0], 'if not CLIENT or MENU_DLL or NativeLoaderLeftoversPopupAutorun then return end')
        self.assertEqual(code[2], 'if NativeLoaderRTXStart and NativeLoaderRTXStart() then return end')
        # both of the loader's files, and the branch whose game needs both (ADR 0308, ADR 0459)
        for loader in ('"bin/win64/winmm.dll"', '"bin/win64/wsock32.dll"', '"garrysmod/bin/win64/lua_shared.dll"',
                       'pcall(file.Exists, name, "BASE_PATH")'):
            self.assertIn(loader, text)
            self.assertLess(text.find(loader), text.find('hook.Add('), loader)
            self.assertLess(text.find(loader), text.find('include('), loader)

    def test_the_window_needs_nothing_else_of_the_add_on(self):
        # The server sends this source to a client whose copy of the add-on it has just removed.
        text = WINDOW.read_text(encoding='utf-8')
        code = '\n'.join(line for line in text.splitlines() if not line.strip().startswith('--'))
        for needed in (r'\binclude\(', r'\brequire\(', r'\bAddCSLuaFile\b', r'(?<![\w.:])L\(', r'\bNativeLoaderRTXStart\b'):
            self.assertIsNone(re.search(needed, code), needed)
        self.assertTrue(code.rstrip().endswith('return { Show = Show }'))

    def test_the_guard_knows_both_files_as_the_packages_own(self):
        guard = (REPO / 'companion/nativeloader/lua/autorun/_nativeloader_guard.lua').read_text(encoding='utf-8')
        lines = guard.splitlines()
        self.assertIn('lua/autorun/client/nativeloader_leftovers_popup.lua', lines)
        self.assertIn('lua/nativeloader/leftovers_window.lua', lines)


class LeftoversTextTests(unittest.TestCase):
    """What a player reads, in all seven languages (ADR 0459)."""

    FILES = ('autorun/client/nativeloader_leftovers_popup.lua', 'autorun/server/nativeloader_leftovers.lua')

    @classmethod
    def setUpClass(cls):
        cls.english = [text for text, refs in companion_i18n.extract()
                       if any(ref.split(':')[0].endswith(cls.FILES) for ref in refs)]
        cls.languages = {'en': {text: text for text in cls.english}, **companion_i18n.check(complete=True)}

    def test_no_text_names_only_one_of_the_loaders_files(self):
        named = [text for text in self.english if 'winmm.dll' in text or 'wsock32.dll' in text]
        self.assertGreaterEqual(len(named), 7)
        for language, table in self.languages.items():
            for text in named:
                for name in ('winmm.dll', 'wsock32.dll'):
                    self.assertIn(name, table[text], f'{language}: {text}')

    def test_the_chat_lines_fit_chat_print(self):
        # Player:ChatPrint takes at most 255 bytes; the Russian lines are the longest.
        lines = [text for text in self.english if text.startswith('RTX Remix was') and 'because' in text]
        self.assertEqual(len(lines), 2)
        for language, table in self.languages.items():
            for text in lines:
                self.assertLessEqual(len(table[text].encode('utf-8')), 255, f'{language}: {table[text]}')


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class LeftoversPopupTests(unittest.TestCase):
    def run_case(self, scenario):
        done = subprocess.run([LUAJIT, str(HARNESS), str(REPO), scenario], capture_output=True, text=True, timeout=20,
                              encoding='utf-8')
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertIn('PASS ' + scenario, done.stdout)

    def test_nothing_in_an_rtx_start(self):
        self.run_case('rtx')

    def test_nothing_while_the_loader_can_start(self):
        # An off switch, for example. The x86-64 branch's game needs winmm.dll alone.
        self.run_case('loader')
        self.run_case('loader-x64')
        self.run_case('loader-x64-both')

    def test_nothing_when_the_game_folder_cannot_be_read(self):
        self.run_case('unreadable')

    def test_the_window_names_the_file_the_loader_misses(self):
        self.run_case('no-wsock32')
        self.run_case('no-winmm')
        self.run_case('no-winmm-x64')
        self.run_case('no-wsock32-french')

    def test_nothing_on_another_machines_server(self):
        self.run_case('remote')

    def test_nothing_read_by_a_player_without_the_loader_who_joins_a_listen_server(self):
        # The host's server sends this file, and the translations without their content: an include of them there
        # made Garry's Mod tell a player without RTX that "nativeloader" is creating errors (seen 2026-12-17).
        self.run_case('joined')

    def test_nothing_when_the_server_removed_the_package(self):
        self.run_case('removed')
        self.run_case('partly')

    def test_nothing_after_dont_show_this_again(self):
        self.run_case('dismissed')

    def test_the_window_with_the_reason_and_what_to_delete(self):
        self.run_case('refused')
        self.run_case('gone-x64')

    def test_the_window_for_a_listen_servers_host(self):
        self.run_case('host')

    def test_the_window_in_the_players_language(self):
        self.run_case('french')

    def test_another_games_state_is_not_this_ones(self):
        self.run_case('stale')
        self.run_case('no-state')

    def test_the_buttons(self):
        self.run_case('click')

    def test_without_the_loaders_journal(self):
        self.run_case('no-journal')

    def test_the_window_writes_only_to_its_folder_and_opens_only_https(self):
        self.run_case('window-paths')


if __name__ == '__main__':
    unittest.main()
