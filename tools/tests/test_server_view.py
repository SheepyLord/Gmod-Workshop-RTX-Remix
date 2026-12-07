"""The server view (loader/client/server_view.lua; ADR 0356, ADR 0364) without a game: the environment a server's own
client Lua runs in on another player's server, against stand-ins for the GMod functions it reads."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
LUAJIT = shutil.which('luajit') or next((str(path) for path in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if path.is_file()), None)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class ServerViewTests(unittest.TestCase):
    def run_case(self, scenario):
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('server_view_harness.lua')),
                                 str(REPO / 'loader/client/server_view.lua'), scenario], cwd=REPO,
                                capture_output=True, encoding='utf-8', errors='replace', timeout=20)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_globals_are_live_and_written_through_and_the_package_names_stay_out(self):
        self.run_case('globals')

    def test_a_server_hook_library_takes_over_once_and_the_package_hooks_stay(self):
        # Review of 2026-12-06: a ULib-shaped library imported the view's copy while the game's table still ran the
        # same hooks, so they ran twice a frame; a hook added later outside the view never ran inside it.
        self.run_case('hooks')

    def test_metatables_and_colours_are_the_games(self):
        self.run_case('metatables')

    def test_the_package_functions_read_like_c_functions(self):
        self.run_case('introspection')

    def test_compiling_running_and_module(self):
        self.run_case('compile')

    def test_libraries_answer_without_the_package_and_take_writes(self):
        self.run_case('facades')

    def test_debug_functions_keep_luas_argument_counts(self):
        # The user's server of 2026-12-06: debug.traceback() answered nil in the view, so its gamemode's hook.Add
        # failed on every call and the client was kicked for too many Lua errors.
        self.run_case('debug')

    def test_the_registry_answers_metatables_as_gmods_does(self):
        # The user's server of 2026-12-06: CW 2.0 reads metatables through debug.getregistry(); the view's copy of
        # GMod's registry table was empty, the weapon bases failed and the client was kicked for too many errors.
        self.run_case('registry')

    def test_a_key_the_server_names_takes_the_players_own_bind(self):
        # The user's request of 2026-12-06: a server's mode or interface takes keys of its own (P for voice); the
        # player's own bind on such a key gives way there unless it is one of GMod's controls (ADR 0368).
        self.run_case('keys')

    def test_a_kept_upvalue_table_is_the_live_one(self):
        # Live check of 2026-12-06: a copy of vgui's panel table left DLib without the game's derma controls.
        self.run_case('panels')


if __name__ == '__main__':
    unittest.main()
