"""Liquid blood's Lua: the hand-over from Blood Overhaul RTX, its questions about the map, and the marks. See test_fluid_blood.py.md."""
import os
import re
import shutil
import subprocess
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
LUA = shutil.which('luajit') or str(Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe')
ADDON = REPO / 'fluid/addon/lua/nlfluid/blood.lua'
NATIVE = REPO / 'fluid/native'


class LiquidBloodTests(unittest.TestCase):
    def test_every_function_that_lua_calls_is_in_the_module(self):
        native = (NATIVE / 'blood_lua.cpp').read_text(encoding='utf-8')
        there = set(re.findall(r'\{"(Blood\w+)", \1\}', native))
        self.assertGreater(len(there), 12)
        called = set(re.findall(r'\b(?:api|native)\.(Blood\w+)', ADDON.read_text(encoding='utf-8')))
        self.assertGreater(len(called), 10)
        self.assertEqual(called - there, set())

    def test_both_sides_agree_on_their_limits(self):
        header = (NATIVE / 'blood.h').read_text(encoding='utf-8')
        lua = ADDON.read_text(encoding='utf-8')
        colours = int(re.search(r'kMostColours = (\d+);', header).group(1))
        self.assertEqual(colours, int(re.search(r'^local MOST = (\d+)', lua, re.M).group(1)))
        self.assertIn(f'drops=%d/{re.search(r"kMostDrops = (\d+);", header).group(1)}', lua)
        self.assertIn(f'pools=%d/{re.search(r"kMostPools = (\d+);", header).group(1)}', lua)

    def test_the_patterns_that_are_chosen_by_name_are_there(self):
        shapes = (REPO / 'packages/blood-overhaul-rtx/nlblood/lua/nlblood/shapes.lua').read_text(encoding='utf-8')
        there = set(re.findall(r'key = "(\w+)"', shapes))
        lua = ADDON.read_text(encoding='utf-8')
        named = set(re.findall(r'(\w+) = \.\d+', re.search(r'local ROUND = \{(.+?)\}', lua).group(1))) | set(re.findall(r'(\w+) = \{ body', lua))
        self.assertEqual(len(named), 6)
        self.assertEqual(named - there, set())


@unittest.skipUnless(Path(LUA).is_file(), 'LuaJIT is not installed')
class LiquidBloodLuaTests(unittest.TestCase):
    def test_scenarios(self):
        for scenario in ('fallback', 'handover', 'rest', 'questions', 'marks', 'things', 'colours', 'pressure',
                         'old_module', 'receivers', 'samples', 'limits', 'clear', 'stream', 'live_off', 'retry', 'filters', 'world'):
            with self.subTest(scenario=scenario):
                run = subprocess.run([LUA, str(REPO / 'tools/tests/fluid_blood_harness.lua'), str(REPO), scenario],
                                     cwd=REPO, capture_output=True, text=True, encoding='utf-8', timeout=20)
                self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
                self.assertIn('PASS ' + scenario, run.stdout)


if __name__ == '__main__':
    unittest.main()
