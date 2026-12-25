"""R19: the Character Motion Importer's server Lua under LuaJIT (reviews H4, L-01 to L-06, L-09, M8, M9 and
the Force Reset miss). See test_motion_server.py.md."""
import json
import lzma
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

REPO = Path(__file__).resolve().parents[2]
ADDON = REPO / 'packages/character-motion-importer/mmd_vmd_npc/lua/mmd_vmd_npc'
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class MotionServerTests(unittest.TestCase):
    def run_lua(self, scenario, *more):
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('motion_server_harness.lua')), scenario, str(ADDON), *more],
                                cwd=REPO, capture_output=True, encoding='utf-8', errors='replace', timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_only_yourself_or_an_admin_selects_and_poses_a_player(self):
        self.run_lua('select')

    def test_a_dance_or_build_on_another_player_is_refused_where_it_starts(self):
        self.run_lua('play')

    def test_force_reset_and_death_leave_another_freeze_alone(self):
        self.run_lua('reset')

    def test_stop_all_stops_your_own_dances(self):
        self.run_lua('stop_all')

    def test_a_leavers_dances_stop(self):
        self.run_lua('disconnect')

    def test_debug_frames_are_paced(self):
        self.run_lua('debug_rate')

    def test_a_removed_dancers_music_stops(self):
        # The user's report of 2026-11-16: the song came back with an NPC spawned later at the dancer's index.
        self.run_lua('dancer_gone_music')

    def test_cvars_come_back_after_a_map_change(self):
        self.run_lua('cvar_shutdown')

    def test_cvars_come_back_after_a_crash(self):
        self.run_lua('cvar_crash')

    def test_a_lua_cvar_comes_back_at_shutdown(self):
        self.run_lua('cvar_lua')

    def test_an_admins_cvar_change_is_kept(self):
        self.run_lua('cvar_admin')

    def test_a_dancer_of_the_life_layer_switches_nothing_off(self):
        self.run_lua('cvar_owned')

    def test_a_playback_reads_no_tracks_and_whole_motions_go(self):
        # The bundled motion is 13 MB of JSON and some 90 MB of tables; a dance needs its music, camera and range.
        packed = ADDON.parents[1] / 'data_static/mmd_vmd_npc/motions/motion_8f38d4be83_98de5fe977.json.xz'
        if packed.stat().st_size < 1024:
            self.skipTest('the bundled motion is a Git LFS pointer')
        scratch = REPO / 'out/tmp'
        scratch.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix='motion-', dir=scratch) as folder:
            motion = Path(folder) / 'motion.json'
            motion.write_bytes(lzma.decompress(packed.read_bytes()))
            # The same with four of its bone tracks, one of them with a role behind its keys, and two flex tracks.
            some = json.loads(motion.read_bytes())
            some['bones'] = some['bones'][:3] + [t for t in some['bones'] if 'role' in t][:1]
            some['flexes'] = some['flexes'][:2]
            some['bone_count'], some['flex_count'] = len(some['bones']), len(some['flexes'])
            small = Path(folder) / 'some.json'
            small.write_text(json.dumps(some, ensure_ascii=False, separators=(',', ':')), encoding='utf-8')
            self.run_lua('playback_motion', str(motion), str(small))

    def test_a_dance_reads_its_built_file_while_it_counts_down(self):
        self.run_lua('built_in_slices')

    def test_a_build_waits_for_its_motion_in_slices(self):
        self.run_lua('build_in_slices')

    def test_built_animations_stay_within_a_byte_budget(self):
        self.run_lua('built_budget')

    def test_build_limits_per_player(self):
        self.run_lua('build_limits')

    def test_keep_expressions_leaves_the_flexes_a_dance_does_not_drive(self):
        self.run_lua('keep_flexes')

    def test_a_dancing_npc_collides_through_its_ragdolls_bodies(self):
        self.run_lua('ragdoll_collision')

    def test_a_dance_holds_its_last_pose_before_the_reference_pose(self):
        self.run_lua('end_hold')

    def test_a_selection_gets_the_built_flags_alone(self):
        self.run_lua('built_flags')

    def test_the_details_walk_tests_no_files_per_motion(self):
        self.run_lua('details_walk')

    def test_an_imported_characters_carriers_share_their_builds(self):
        # ADR 0259: a build solved on one carrier is written under the build model's name and found by the others.
        self.run_lua('build_model')

    def test_a_dance_starts_at_the_frame_the_debug_window_asks_for(self):
        # ADR 0435: the epoch moves back by the frames skipped; other requests start at the first frame.
        self.run_lua('play_from_frame')

    def test_a_dances_music_messages_carry_its_motion_and_epoch(self):
        # ADRs 0433 and 0434: every client keeps its song where the dance is and may play its own music.
        self.run_lua('audio_messages')

    def test_a_preview_frame_does_not_reset_a_dancer(self):
        # ADR 0435: a debug frame still on its way when the window's dance starts leaves the dance's pose alone.
        self.run_lua('debug_apply_dancing')

    def test_the_main_chunk_stays_below_luas_local_limit(self):
        # sv_commands.lua's main chunk is near Lua's 200 locals: LuaJIT refuses to load it past that.
        result = subprocess.run([LUAJIT, '-e', f"assert(loadfile([[{ADDON / 'sv_commands.lua'}]]))"],
                                cwd=REPO, capture_output=True, encoding='utf-8', errors='replace', timeout=60)
        self.assertEqual(result.returncode, 0, result.stderr)


if __name__ == '__main__':
    unittest.main()
