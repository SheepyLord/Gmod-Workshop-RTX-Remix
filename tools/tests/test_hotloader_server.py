"""R19: Model Hotloader's server and client Lua under LuaJIT (reviews L-02, L-07, L-08, MH-05). See
test_hotloader_server.py.md."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

REPO = Path(__file__).resolve().parents[2]
LUA = REPO / 'packages/model-hotloader/mmd_hotloader/lua/mmdhl'
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


def between(text: str, start: str, end: str) -> str:
    """The production code from `start` up to (not including) `end`."""
    first = text.index(start)
    return text[first:text.index(end, first)]


def slices(folder: Path) -> str:
    """Code the harness cannot load from whole files: carrier.lua uses Garry's Mod's `continue`,
    and sharing.lua's server part reads the cache at load."""
    sharing = (folder / 'sharing.lua').read_text(encoding='utf8')
    carrier = (folder / 'carrier.lua').read_text(encoding='utf8')
    return ('-- slice sharing\n' + between(sharing, ' function mmdhl.CanEdit(', ' local function save()') + '-- end sharing\n'
            '-- slice rigs\n' + between(sharing, ' mmdhl.previewRigs=mmdhl.previewRigs or {}', '\nelse\n') + '-- end rigs\n'
            '-- slice identity\n' + between(carrier, 'local function networkedAsset(ent)', '-- Client-only entities (corpses')
            + between(carrier, 'local absentRigs={}', 'function mmdhl.GetMetadata(ent)') + '-- end identity\n'
            '-- slice carrier\n' + between(carrier, " net.Receive('mmdhl_collision_mesh',function(_,p)",
                                             " net.Receive('mmdhl_native_morph',") + '-- end carrier\n')


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class HotloaderServerTests(unittest.TestCase):
    def run_lua(self, scenario, *more):
        scratch = REPO / 'out/tmp'
        scratch.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix='hl-server-', dir=scratch) as folder:
            selected = Path(folder) / 'slices.lua'
            selected.write_bytes(slices(LUA).encode('utf8'))
            result = subprocess.run([LUAJIT, str(Path(__file__).with_name('hotloader_server_harness.lua')), scenario,
                                     str(LUA), str(selected), *more], cwd=REPO, capture_output=True, encoding='utf8',
                                    errors='replace', timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_only_the_owner_or_an_admin_removes_or_replaces_a_character(self):
        self.run_lua('remove')

    def test_a_prop_attaches_only_to_a_target_within_reach(self):
        self.run_lua('attach')

    def test_collision_meshes_keep_the_clients_pace(self):
        self.run_lua('mesh')

    def test_remote_shapes_the_module_dropped_are_asked_for_again(self):
        self.run_lua('scene')

    def test_the_scene_rests_while_nothing_moves(self):
        self.run_lua('scene_at_rest')

    def test_a_spawn_leaves_no_carrier_behind(self):
        self.run_lua('spawn_memory')

    def test_a_spawn_does_its_work_in_parts(self):
        self.run_lua('spawn_frames')

    def test_every_spawn_ends_once_whatever_happens(self):
        for seed in range(1, 5):
            with self.subTest(seed=seed):
                self.run_lua('random', str(seed))

    def test_a_character_waits_for_its_pictures(self):
        self.run_lua('spawn_waits')

    def test_a_cached_character_skips_the_fixed_timer_delays(self):
        self.run_lua('spawn_cached')

    # The review of 2026-11-16.
    def test_one_replacement_at_a_time_under_the_gamemodes_rules(self):
        self.run_lua('replace_burst')

    def test_resets_are_paced_and_only_the_requester_is_told(self):
        self.run_lua('reset')

    def test_the_legacy_dupe_factory_takes_only_look_and_place(self):
        self.run_lua('dupe_factory')

    def test_spawn_sizes_share_carriers_and_player_models_wait(self):
        self.run_lua('spawn_quantize')

    def test_a_piece_placed_where_it_was_is_at_its_model(self):
        self.run_lua('separator_place')

    def test_local_host_settings_without_remote_userinfo(self):
        self.run_lua('userinfo')

    def test_npc_health_travels_with_a_spawn_request(self):
        self.run_lua('spawn_preference')

    def test_listen_host_prop_tool_keeps_local_choices(self):
        self.run_lua('prop_tool_settings')

    def test_a_hotloader_server_is_told_the_choices_it_reads_without_a_request(self):
        # Review of 2026-12-07 (ADR 0371): since ADR 0345 another player's Static Prop tool placed with the defaults
        # on a server that runs the Hotloader, and their NPC health was lost outside the library's request.
        self.run_lua('settings_sync')

    def test_a_dance_asks_little_about_eye_bones(self):
        self.run_lua('eyes')

    def test_saved_rigs_are_bounded_and_previews_never_saved(self):
        self.run_lua('rigs')


if __name__ == '__main__':
    unittest.main()
