"""The Advanced MMD Animation Player keeps the feet on the ground (ADR 0463), under LuaJIT; and its settings against the
tool's page and the nine catalogs. No game. See test_mmd_ground.py.md."""
import os
import re
import shutil
import subprocess
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
LUA = REPO / 'packages/character-motion-importer/mmd_vmd_npc/lua'
ADDON = LUA / 'mmd_vmd_npc'
STOOL = LUA / 'weapons/gmod_tool/stools/mmd_vmd_npc.lua'
AUTORUN = LUA / 'autorun/mmd_vmd_npc.lua'
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)
KEYS = ('ground_feet', 'ground_feet_help', 'height_offset', 'height_offset_help')


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class GroundTests(unittest.TestCase):
    def run_lua(self, scenario):
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('mmd_ground_harness.lua')), scenario, str(ADDON)],
                                cwd=REPO, capture_output=True, encoding='utf-8', errors='replace', timeout=120)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_soles_of_a_standing_dancer(self):
        self.run_lua('standing')

    def test_soles_through_slow_and_quick_knee_bends(self):
        self.run_lua('crouch')

    def test_a_dancer_on_its_toes(self):
        self.run_lua('tiptoe')

    def test_jumps_keep_their_height(self):
        self.run_lua('jump')

    def test_a_rise_too_small_for_a_jump_goes(self):
        self.run_lua('small_rise')

    def test_the_hips_carry_a_dancer_that_sits(self):
        self.run_lua('sitting')

    def test_the_knees_carry_a_dancer_that_kneels(self):
        self.run_lua('kneeling')

    def test_a_dancer_that_lies_on_its_back(self):
        self.run_lua('lying')

    def test_a_scene_cut_has_a_floor_on_each_side(self):
        self.run_lua('cut')

    def test_a_step_goes_and_a_stage_stays(self):
        self.run_lua('stage')

    def test_bodies_from_half_to_twice_the_size(self):
        self.run_lua('sizes')

    def test_high_heels(self):
        self.run_lua('heels')

    def test_the_motions_body_is_the_importers(self):
        self.run_lua('motion_body')

    def test_a_motion_made_on_another_model(self):
        self.run_lua('other_motion_body')

    def test_where_the_soles_are_from_a_rig_or_a_mesh(self):
        self.run_lua('shapes')

    def test_slices_give_the_same_heights(self):
        self.run_lua('slices')

    def test_the_message_to_the_players_client(self):
        self.run_lua('message')

    def test_no_body_keeps_the_old_constant(self):
        self.run_lua('no_body')

    def test_the_skeleton_as_the_engine_gives_it(self):
        self.run_lua('capture')

    def test_what_the_two_settings_do(self):
        self.run_lua('choices')

    def test_server_and_client_put_the_pelvis_at_one_height(self):
        # The slider was taken out of use once because they did not (cl_menu.lua, "bugged").
        self.run_lua('writers')

    def test_the_camera_round_a_dancer_of_any_size(self):
        self.run_lua('camera')


class GroundSettingsTests(unittest.TestCase):
    def test_the_file_is_sent_and_included(self):
        text = AUTORUN.read_text(encoding='utf-8')
        self.assertIn('AddCSLuaFile("mmd_vmd_npc/sh_ground.lua")', text)
        self.assertIn('util.AddNetworkString("mmdvmd_ground")', text)
        self.assertIn('util.AddNetworkString("mmdvmd_ground_way")', text)
        self.assertLess(text.index('include("mmd_vmd_npc/sh_core.lua")'), text.index('include("mmd_vmd_npc/sh_ground.lua")'))
        self.assertLess(text.index('include("mmd_vmd_npc/sh_ground.lua")'), text.index('include("mmd_vmd_npc/sv_commands.lua")'))

    def test_the_tools_page_has_both_settings(self):
        text = STOOL.read_text(encoding='utf-8')
        self.assertRegex(text, r'add_checkbox_with_help\(playbackTab, L\("mmd_vmd_npc\.ui\.ground_feet"\), "mmd_vmd_npc_ground_feet"')
        self.assertRegex(text, r'add_slider\(playbackTab, L\("mmd_vmd_npc\.ui\.height_offset"\), "mmd_vmd_npc_height_offset", -16, 16, 1\)')
        self.assertIn('ground_feet = "1",', text)
        self.assertIn('height_offset = "0",', text)

    def test_nothing_uses_the_old_setting(self):
        # Its saved -2.5 would lower every dance a second time.
        for path in LUA.rglob('*.lua'):
            self.assertNotIn('pelvis_z_offset', path.read_text(encoding='utf-8'), path.name)

    def test_the_texts_are_in_nine_languages(self):
        catalogs = {p.stem: p.read_text(encoding='utf-8') for p in (ADDON / 'i18n').glob('*.lua')}
        self.assertEqual(sorted(catalogs), ['ar', 'en', 'es', 'fr', 'ja', 'ko', 'ru', 'zh', 'zh-tw'])
        found = {}
        for language, text in catalogs.items():
            for key in KEYS:
                match = re.findall(r'\["mmd_vmd_npc\.ui\.%s"\] = "([^"\n]+)",' % key, text)
                self.assertEqual(len(match), 1, (language, key))
                found[language, key] = match[0]
        for language in catalogs:
            for key in KEYS:
                if language != 'en':
                    self.assertNotEqual(found[language, key], found['en', key], (language, key))


if __name__ == '__main__':
    unittest.main()
