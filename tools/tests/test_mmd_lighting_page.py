"""The Advanced MMD Animation Player's RTX Lighting settings also in the spawn menu's RTX Remix tab: one builder
(MMDVMDNPC.BuildLightingControls in cl_flashlight.lua) for the tool's sub-tab and the Lights page, registered in
RTX starts only. Runs the shipped Lua under LuaJIT with a mocked GMod."""
import os
import re
import shutil
import subprocess
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
LUA = shutil.which('luajit') or str(Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe')
HARNESS = REPO / 'tools/tests/mmd_lighting_page_harness.lua'
LUAROOT = REPO / 'packages/character-motion-importer/mmd_vmd_npc/lua'
TOOL = LUAROOT / 'weapons/gmod_tool/stools/mmd_vmd_npc.lua'
CORE = LUAROOT / 'mmd_vmd_npc/sh_core.lua'


class LightingPageTests(unittest.TestCase):
    def run_mode(self, mode: str) -> None:
        r = subprocess.run([LUA, str(HARNESS), str(LUAROOT), mode], capture_output=True, text=True)
        self.assertEqual(r.returncode, 0, r.stdout + r.stderr)
        self.assertIn(f'PASS lighting {mode}', r.stdout)

    @unittest.skipUnless(Path(LUA).is_file(), 'LuaJIT is not installed')
    def test_page_registered_in_rtx_starts_with_the_same_controls(self):
        self.run_mode('rtx')

    @unittest.skipUnless(Path(LUA).is_file(), 'LuaJIT is not installed')
    def test_nothing_registered_without_rtx(self):
        self.run_mode('norx')
        self.run_mode('unknown')

    def test_tool_subtab_uses_the_shared_builder(self):
        text = TOOL.read_text(encoding='utf8')
        self.assertIn('MMDVMDNPC.BuildLightingControls(lightingTab)', text)
        self.assertNotIn('mmd_vmd_npc_flashlight_', text)

    def test_page_label_in_every_language(self):
        text = CORE.read_text(encoding='utf8')
        self.assertEqual(len(re.findall(r'\["mmd_vmd_npc\.lighting\.page"\]', text)),
                         len(re.findall(r'\["mmd_vmd_npc\.ui\.tab\.lighting"\]', text)))


if __name__ == '__main__':
    unittest.main()
