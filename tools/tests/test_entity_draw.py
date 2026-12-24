"""The RTX fixes' entity draw fix and the render core's collector pacing, in LuaJIT with stand-ins for the engine."""
from pathlib import Path
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
LUA = REPO / 'packages/fixes/garrysmod/garrysmod/addons/remixbinary/lua/remixlua/cl'
LUAJIT = shutil.which('luajit')


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class EntityDrawTests(unittest.TestCase):
    def run_lua(self, scenario, file):
        result = subprocess.run([LUAJIT, str(REPO / 'tools/tests/entity_draw_harness.lua'), scenario, str(LUA / file)],
                                capture_output=True, text=True, encoding='utf-8', errors='replace', timeout=120)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_what_a_draw_tells_the_engine(self):
        self.run_lua('draws', 'cl_rtx_misc.lua')

    def test_a_collection_starts_when_there_is_something_to_collect(self):
        self.run_lua('collector', 'customrender/render_core.lua')

    def test_the_collector_setting_turns_it_off(self):
        self.run_lua('collector_off', 'customrender/render_core.lua')

    def test_without_newproxy_every_frame_steps(self):
        self.run_lua('collector_old', 'customrender/render_core.lua')


if __name__ == '__main__':
    unittest.main()
