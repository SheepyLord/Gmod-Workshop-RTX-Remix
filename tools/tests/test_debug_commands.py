"""The companion's debug commands (ADR 0336, ADR 0341, ADR 0343): read-only reports and unsigned probes in a game
the player hosts, run in LuaJIT."""
from pathlib import Path
import subprocess
import unittest

from test_leftovers_lua import LUAJIT, REPO

SCRIPT = REPO / "companion/nativeloader/lua/autorun/client/nativeloader_debug.lua"
HARNESS = Path(__file__).with_name("debug_commands_harness.lua")


@unittest.skipUnless(LUAJIT, "LuaJIT is not installed")
class DebugCommandTests(unittest.TestCase):
    def run_case(self, scenario):
        result = subprocess.run([LUAJIT, str(HARNESS), str(SCRIPT), scenario], cwd=REPO, capture_output=True,
                                encoding="utf-8", errors="replace", timeout=20)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("PASS " + scenario, result.stdout)

    def test_a_probe_written_while_the_game_runs_runs_once_with_its_output(self):
        self.run_case("probe")

    def test_a_probe_from_before_this_game_started_is_refused(self):
        # The user's "when game running only": a probe kept from an earlier start never runs.
        self.run_case("stale")

    def test_only_named_files_of_the_probes_folder_are_read(self):
        # The user's "but not ones in addons/": a name never reaches another folder.
        self.run_case("names")

    def test_failures_are_reported_and_the_console_functions_restored(self):
        self.run_case("errors")

    def test_another_players_server_gets_no_debug_command_at_all(self):
        # ADR 0343: a remote client realm registers neither command, so a server-side probe cannot list or run one.
        for scenario in ("remote", "multiplayer"):
            with self.subTest(scenario=scenario):
                self.run_case(scenario)

    def test_single_player_and_a_listen_host_keep_the_commands(self):
        self.run_case("single")
        self.run_case("probe")

    def test_a_realm_that_outlives_its_host_state_refuses_before_file_access(self):
        self.run_case("left_host")

    def test_late_listen_host_and_map_exit_keep_commands_in_the_right_realm(self):
        self.run_case("late_host")
        self.run_case("host_exit")

    def test_reports_are_read_only_and_name_no_player(self):
        self.run_case("reports")

    def test_nothing_without_an_rtx_start(self):
        self.run_case("no_rtx")

    def test_the_render_guard_lists_the_script_as_the_package_own(self):
        guard = (REPO / "companion/nativeloader/lua/autorun/_nativeloader_guard.lua").read_text(encoding="utf-8")
        self.assertIn("lua/autorun/client/nativeloader_debug.lua", guard)


if __name__ == "__main__":
    unittest.main()
