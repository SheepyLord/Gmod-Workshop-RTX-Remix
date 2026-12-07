"""Verify the complete scoped client initializer without a game or GPU."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
RTX_LUA = Path(os.environ.get('NATIVELOADER_TEST_RTX_LUA',
    REPO / 'packages/fixes/garrysmod/garrysmod/addons/remixbinary/lua/autorun/cl_rtx.lua'))
LUAJIT = shutil.which('luajit') or next((str(path) for path in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if path.is_file()), None)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class MPBootstrapTests(unittest.TestCase):
    def run_case(self, scenario):
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('mp_bootstrap_harness.lua')),
                                 str(REPO / 'loader/client/bootstrap.lua'), scenario, str(RTX_LUA)], cwd=REPO,
                                capture_output=True, encoding='utf-8', errors='replace', timeout=20)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_scoped_loading_and_lifecycle(self):
        self.run_case('normal')

    def test_owned_script_error_is_reported_and_other_roots_continue(self):
        self.run_case('script_error')

    def test_remote_owned_messages_stay_local_even_when_a_server_pools_the_channel(self):
        self.run_case('network')

    def test_normal_hardware_skinning_reloads_initially_and_after_map_initialization(self):
        for scenario in ('model_reload_normal_nil', 'model_reload_normal_false', 'model_reload_normal_retry'):
            with self.subTest(scenario=scenario):
                self.run_case(scenario)

    def test_the_final_flush_runs_with_queued_rendering_off(self):
        # R4-28: the late flush raced the material system's thread. It switches mat_queue_mode to 0,
        # waits frames, flushes and puts the player's value back; already off, it flushes at once; a
        # switch that does not take skips the flush and says so.
        for scenario in ('model_reload_normal_nil', 'model_reload_normal_queue_off', 'model_reload_normal_queue_refused'):
            with self.subTest(scenario=scenario):
                self.run_case(scenario)

    def test_verified_late_hardware_skinning_never_flushes_world_model_cache(self):
        for scenario in ('model_reload_verified_match', 'model_reload_verified_mismatch',
                         'model_reload_verified_missing'):
            with self.subTest(scenario=scenario):
                self.run_case(scenario)

    def test_realm_readiness_and_singleplayer_guards(self):
        for scenario in ('single_player', 'not_ready', 'server', 'menu', 'no_api', 'missing_api'):
            with self.subTest(scenario=scenario):
                self.run_case(scenario)

    def test_a_payload_normal_loading_already_ran_is_not_run_twice(self):
        for scenario in ('normal_load', 'normal_load_allowcslua', 'normal_load_server', 'normal_load_marker'):
            with self.subTest(scenario=scenario):
                self.run_case(scenario)

    def test_server_delivered_entity_definitions_are_kept(self):
        self.run_case('server_entity')

    def test_another_verified_packages_lua_runs_and_is_reported(self):
        # ADR 0336: a subscribed Workshop RTX package's Lua (the gm_construct remaster's shape) joins the payload: its
        # autorun includes its own file, which reads its own data on the LUA path; the payload names the package.
        self.run_case('other_package')

    def test_private_hooks_are_removed_answer_fully_and_globals_read_live(self):
        # Review of 2026-12-06: with the module's private hooks (on in game), hook.Remove removes a private hook, the
        # package's GetTable lists it, a hook answers with six values, and rawget(_G) reads the game's globals live.
        self.run_case('private_hooks')
