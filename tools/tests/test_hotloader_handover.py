"""Whoever is alive and in sight is drawn, while a character's NPC and the body that stands in for it change places."""
import os
from pathlib import Path
import re
import shutil
import subprocess
import unittest
REPO = Path(__file__).resolve().parents[2]
LUA = shutil.which('luajit') or str(Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe')


@unittest.skipUnless(Path(LUA).is_file(), 'LuaJIT unavailable')
class HandoverTests(unittest.TestCase):
    def run_lua(self, scenario, *more):
        for hearing in more[:1] or ('deaf', 'hears'):
            result = subprocess.run([LUA, str(REPO / 'tools/tests/hotloader_handover_harness.lua'), scenario,
                                     str(REPO / 'packages/model-hotloader/mmd_hotloader/lua/mmdhl'), hearing, *more[1:]],
                                    capture_output=True, text=True, timeout=120)
            self.assertEqual(result.returncode, 0, f'{hearing}: {result.stdout}{result.stderr}')
            self.assertIn('PASS ' + scenario, result.stdout)

    def test_one_world_goes_to_and_fro_in_sight(self):
        self.run_lua('in_sight')

    def test_one_that_is_itself_again_out_of_sight_is_seen_when_it_comes(self):
        self.run_lua('out_of_sight')

    def test_one_whose_world_was_let_go_meanwhile_is_seen(self):
        self.run_lua('world_let_go')

    def test_a_body_with_other_joints_shows_the_same_world(self):
        self.run_lua('other_physics')

    def test_another_add_on_that_hides_what_is_far_off_hides_no_character(self):
        self.run_lua('hidden_far_off')

    def test_a_body_is_drawn_in_its_own_pose_from_the_first_picture(self):
        self.run_lua('its_own_pose')

    def test_a_world_waits_for_news_that_comes_some_frames_later(self):
        self.run_lua('some_frames_apart')

    def test_the_dead_do_not_stand_up_out_of_their_corpse(self):
        self.run_lua('killed')

    def test_a_corpse_has_its_dead_ones_world_at_once(self):
        self.run_lua('plain_death')

    def test_an_old_corpse_takes_nothing_from_a_living_one(self):
        self.run_lua('wrong_name')

    def test_no_two_lives_have_the_same_number(self):
        folder = REPO / 'packages/model-hotloader/mmd_hotloader/lua/mmdhl'
        given = []
        for path in folder.glob('*.lua'):
            text = path.read_text(encoding='utf-8')
            given += [(path.name, value) for value in re.findall(r"SetNW2Int\('MMDHLGeneration',([^\n]*?\)|\d+)\)", text)]
        self.assertGreaterEqual(len(given), 3)
        self.assertEqual({value for _, value in given}, {'mmdhl.NewGeneration()'}, given)
        carrier = (folder / 'carrier.lua').read_text(encoding='utf-8')
        self.assertIn('function mmdhl.NewGeneration() generations=generations+1 return generations end', carrier)

    def test_whatever_goes_wrong_is_put_right_within_half_a_second(self):
        self.run_lua('watched')

    def test_nobody_alive_in_sight_is_ever_undrawn(self):
        for seed in ('7', '8'):
            self.run_lua('soak', 'mixed', seed)


if __name__ == '__main__':
    unittest.main()
