"""ADR 0376: the Model Hotloader's poses for a character's own bones (mmdhl/bone_pose.lua) under LuaJIT. See
test_hotloader_bone_pose.py.md."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
LUA = REPO / 'packages/model-hotloader/mmd_hotloader/lua/mmdhl'
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class HotloaderBonePoseTests(unittest.TestCase):
    def run_lua(self, scenario):
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('hotloader_bone_pose_harness.lua')), scenario,
                                 str(LUA)], cwd=REPO, capture_output=True, encoding='utf8', errors='replace', timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_poses_are_checked_and_turns_come_back(self):
        self.run_lua('math')

    def test_the_server_keeps_networks_and_clears_poses(self):
        self.run_lua('server')

    def test_the_window_needs_edit_bones_permission_and_keeps_a_pace(self):
        self.run_lua('action')

    def test_the_client_applies_only_changed_poses_and_clears_the_rest(self):
        self.run_lua('client')

    def test_the_bone_list_names_the_bones_the_carrier_drives(self):
        self.run_lua('bones')


class HotloaderBonePoseWiringTests(unittest.TestCase):
    """The add-on loads the file, hands it the window's messages and the client's poses, and every phrase it asks
    for is in the English catalog."""

    def test_the_add_on_loads_and_uses_it(self):
        autorun = (LUA.parent / 'autorun/mmdhl.lua').read_text(encoding='utf8')
        self.assertIn("AddCSLuaFile('mmdhl/bone_pose.lua')", autorun)
        self.assertIn("include('mmdhl/bone_pose.lua')", autorun)
        server = (LUA / 'server.lua').read_text(encoding='utf8')
        self.assertIn("mmdhl.bonePose.ServerAction(p,ent,action,value)", server)
        instances = (LUA / 'instances.lua').read_text(encoding='utf8')
        self.assertIn('mmdhl.bonePose.Apply(', instances)
        self.assertNotIn("if raw~='' then native.SetBonePose", instances)
        carrier = (LUA / 'carrier.lua').read_text(encoding='utf8')
        self.assertNotIn('function mmdhl.SetManualBonePose', carrier)
        guard = (REPO / 'companion/nativeloader/lua/autorun/_nativeloader_guard.lua').read_text(encoding='utf8')
        self.assertIn('lua/mmdhl/bone_pose.lua\n', guard)

    def test_every_phrase_is_in_the_catalogs(self):
        import re
        source = (LUA / 'bone_pose.lua').read_text(encoding='utf8')
        keys = set(re.findall(r"L'(bone_pose\.[a-z_]+)'", source)) | set(re.findall(r"L\('(bone_pose\.[a-z_]+)'", source))
        keys |= {'bone_pose.' + k for k in re.findall(r"\{'(turn_[xyz]|move_[xyz])',", source)}
        keys |= {'bone_pose.scale', 'bone_pose.scale_x', 'bone_pose.scale_y', 'bone_pose.scale_z'}
        self.assertGreaterEqual(len(keys), 18)
        for language in ('en', 'fr', 'ja', 'ko', 'ru', 'zh-cn', 'zh-tw'):
            catalog = (LUA.parent.parent / 'resource/localization' / language / 'mmdhl.properties').read_text(encoding='utf8')
            for key in keys:
                self.assertIn('\nmmdhl.' + key + '=', catalog, language + ': ' + key)


if __name__ == '__main__':
    unittest.main()
