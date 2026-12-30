"""The tool "Glass & Optics" without the game: see test_nlglass_optics.py.md."""
from pathlib import Path
import re
import subprocess
import sys
import unittest

from test_glass_map import luajit

ROOT = Path(__file__).resolve().parents[2]
LUA = ROOT / 'glass/addon/lua'
sys.path.insert(0, str(ROOT / 'tools' / 'glass'))
try:
    import tags
except ImportError:
    tags = None


@unittest.skipUnless(luajit(), 'LuaJIT is not installed')
class OpticsLuaTests(unittest.TestCase):
    def run_mode(self, *mode):
        done = subprocess.run([luajit(), 'tools/tests/nlglass_optics_harness.lua', 'glass/addon/lua', *mode], cwd=ROOT, capture_output=True, encoding='utf-8', errors='replace', timeout=120)
        self.assertEqual(done.returncode, 0, done.stdout[-500:] + done.stderr)
        return done.stdout

    def test_every_body_is_closed_and_has_the_true_surfaces_normals(self):
        self.assertIn('shapes OK', self.run_mode('shapes'))

    def test_its_collision_is_convex_parts_within_it(self):
        self.assertIn('physics OK', self.run_mode('physics'))

    def test_looks_texts_focal_lengths_and_slots(self):
        self.assertIn('looks OK', self.run_mode('looks'))

    def test_tool_entity_server_and_client(self):
        self.assertIn('engine OK', self.run_mode('engine'))

    def test_the_tools_page_and_the_settings(self):
        self.assertIn('page OK', self.run_mode('page'))

    def test_a_mesh_as_text(self):
        rows = self.run_mode('dump', 'prism').splitlines()
        self.assertEqual([len(row.split()) for row in rows], [18] * 8)


class OpticsFilesTests(unittest.TestCase):
    @unittest.skipUnless(tags, 'numpy is not installed')
    def test_the_module_knows_the_slots_by_the_hashes_of_their_textures(self):
        self.assertEqual((ROOT / 'glass/native/optic_tags.inl').read_text(encoding='utf-8'), tags.native(), 'python tools/glass/tags.py --native glass/native/optic_tags.inl')
        self.assertEqual(len({tags.texture_hash(name) for name in [*tags.TAGS, *tags.SLOTS]}), len(tags.TAGS) + 96)

    def test_lua_module_and_textures_agree_on_names_and_numbers(self):
        optics, client = ((LUA / 'nlglass' / name).read_text(encoding='utf-8') for name in ('optics.lua', 'optics_client.lua'))
        header = (ROOT / 'glass/native/rtx_optics_api.h').read_text(encoding='utf-8')
        self.assertIn('SLOTS=96', optics)
        self.assertIn('kOpticSlots=96', (ROOT / 'glass/native/optics.h').read_text(encoding='utf-8'))
        for lua, name in (('METAL', 'RTXOPTICS_METAL'), ('QUIET', 'RTXOPTICS_NO_CAUSTICS')):
            self.assertEqual(re.search(lua + r'=(\d)', optics).group(1), re.search(name + r' = (\d)', header).group(1))
        self.assertIn('"nlglass/optic/%02d"', client)

    def test_the_add_on_loads_and_sends_every_file(self):
        start = (LUA / 'autorun/nlglass.lua').read_text(encoding='utf-8')
        lists = ' '.join(re.findall(r'^local (?:shared|client)=\{(.*?)\}', start, re.M))
        for name in ('optics_shapes', 'optics', 'optics_client', 'optics_panel', 'caustics'):
            self.assertIn(f'"{name}"', lists)
            self.assertIn(f'include("nlglass/{name}.lua")', start)
        self.assertNotIn('"optics_server"', lists)
        self.assertIn('include("nlglass/optics_server.lua")', start)


if __name__ == '__main__':
    unittest.main()
