"""What the glass add-on looks like: bent cracks and shards (shape.lua), the crumbs' bounds, and the package's own materials."""
import hashlib
import json
from pathlib import Path
import re
import struct
import subprocess
import sys
import unittest

from test_glass_map import luajit

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / 'tools' / 'glass'))
sys.path.insert(0, str(ROOT / 'skills' / 'workshop-content-pack' / 'scripts'))
try:
    import numpy  # noqa: F401
    import tags
    import materials
except ImportError:
    tags = materials = None


@unittest.skipUnless(luajit(), 'LuaJIT is not installed')
class LookTests(unittest.TestCase):
    def run_lua(self, *args):
        done = subprocess.run([luajit(), *map(str, args)], cwd=ROOT, capture_output=True, encoding='utf-8', errors='replace', timeout=120)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        return done.stdout

    def test_panes_cracks_and_shards_cover_what_the_fracture_left(self):
        self.assertIn('glass look OK', self.run_lua('tools/tests/glass_look_harness.lua', 'glass/addon/lua'))

    def test_what_falls_breaks_once_and_what_is_struck_as_often_as_one_likes(self):
        self.assertIn('falls OK', self.run_lua('tools/tests/glass_debris_harness.lua', 'glass/addon/lua', 'tools/qa/glass_debris_jolt_probe.lua', 'falls'))

    def test_what_lets_go_later_hangs_until_then_and_costs_nothing_behind_the_eye(self):
        self.assertIn('hanging OK', self.run_lua('tools/tests/glass_debris_harness.lua', 'glass/addon/lua', 'tools/qa/glass_debris_jolt_probe.lua', 'hanging'))

    def test_the_module_names_the_renderer_the_version_every_client_of_the_package_names(self):
        # The renderer keeps one version for all of them, the last one's (ADR 0445): said 0.1000.4, whoever started later had the other's surfaces and materials read wrong.
        source = (ROOT / 'glass/native/grain_view.cpp').read_text(encoding='utf-8')
        self.assertIn('constexpr std::uint64_t kApi=REMIXAPI_VERSION_MAKE(0,1000,1);', source)
        self.assertEqual(re.findall(r'library\.version=(.*?);', source), ['kApi'])
        self.assertNotIn('REMIXAPI_VERSION_MAJOR', source)
        self.assertEqual(len(re.findall(r'remixapi_MeshInfoSurfaceTriangles \w+\[', source)), 0, 'an array of them has the size of the header, not of the version named')

    def test_the_finest_glass_is_the_native_worlds_and_a_sheet_comes_down_as_one(self):
        self.assertIn('grains OK', self.run_lua('tools/tests/glass_debris_harness.lua', 'glass/addon/lua', 'tools/qa/glass_debris_jolt_probe.lua', 'grains'))

    def test_source_is_told_of_loose_glass_once_lights_it_by_its_place_and_costs_the_path_tracer_nothing(self):
        self.assertIn('source OK', self.run_lua('tools/tests/glass_debris_harness.lua', 'glass/addon/lua', 'tools/qa/glass_debris_jolt_probe.lua', 'source'))

    def test_a_pane_in_source_has_the_light_of_its_place_and_the_path_tracers_loop_is_its_own(self):
        self.assertIn('panes in Source OK', self.run_lua('tools/tests/glass_look_harness.lua', 'glass/addon/lua', 'source'))

    def test_native_and_lua_read_the_same_bytes_of_source_meshes(self):
        # Each side checks these numbers for itself (test_source_view.cpp, mode source of the harness): here, that they are the same ones.
        native = (ROOT / 'glass/native/tests/test_source_view.cpp').read_text(encoding='utf-8')
        lua = (ROOT / 'tools/tests/glass_debris_harness.lua').read_text(encoding='utf-8')
        for name, size in (('die', 28), ('sheet', 32), ('placed', 34)):
            numbers = re.search(r'const std::uint8_t ' + name + r'\[\]\{([\d,]+)\};', native).group(1)
            self.assertEqual(numbers.count(',') + 1, size, name)
            self.assertIn('string.char(' + numbers + ')', lua, name)

    def test_crumbs_and_dice_are_bounded_and_end_as_one_mesh(self):
        self.assertIn('crumbs OK', self.run_lua('tools/tests/glass_debris_harness.lua', 'glass/addon/lua', 'tools/qa/glass_debris_jolt_probe.lua', 'crumbs'))


@unittest.skipUnless(tags, 'numpy is not installed')
class MaterialTests(unittest.TestCase):
    def test_a_tags_hash_is_the_runtimes(self):
        # XXH64 with seed 0 of whole stripes: the reference implementation's own answers.
        self.assertEqual('%016X' % tags.xxh64(bytes(32)), 'F6E9BE5D70632CF5')
        try:
            import vtf_hash
        except ImportError:
            self.skipTest('xxhash is not installed')
        for name in tags.TAGS:
            self.assertIn(tags.texture_hash(name), {a for a, _ in vtf_hash.texture_hashes(tags.vtf(name))}, name)

    def test_a_tag_keeps_its_largest_mip_at_every_texture_detail(self):
        seen = set()
        for name in tags.TAGS:
            data = tags.vtf(name)
            signature, major, minor, header, width, height, flags = struct.unpack_from('<4sIIIHHI', data)
            self.assertEqual((signature, major, minor, width, height), (b'VTF\0', 7, 2, 16, 16), name)
            self.assertTrue(flags & 0x200, name + ': NOLOD (ADR 0426)')
            self.assertEqual(len(data), header + sum((16 >> m) ** 2 * 4 for m in range(5)), name)
            self.assertEqual(data[-16 * 16 * 4:], tags.pixels(name).tobytes(), 'the largest mip comes last')
            seen.add(tags.texture_hash(name))
        self.assertEqual(len(seen), len(tags.TAGS), 'a hash of its own for each')

    def test_every_material_belongs_to_a_tag_and_to_pictures_that_are_made(self):
        source = (ROOT / 'tools/glass/textures.py').read_text(encoding='utf-8')
        made = set(re.findall(r"save\(folder, '(\w+)', '(\w)'", source)) | {('wave', 'n'), ('crumb', 'a'), ('mirror', 'a')}
        layer = materials.layer()
        for name, inputs in materials.MATERIALS.items():
            self.assertIn(name, tags.TAGS)
            self.assertIn(f'over "mat_{tags.texture_hash(name)}"', layer)
            for key, value in inputs.items():
                if key.endswith('_texture'):
                    self.assertIn(tuple(value.split('.')), made, name)
            if inputs['mdl'] == 'AperturePBR_Opacity':
                self.assertIn('diffuse_texture', inputs, name + ': without a picture the tag\'s dark noise is its colour')

    def test_the_rain_is_cut_as_it_was_drawn(self):
        source = (ROOT / 'tools/glass/textures.py').read_text(encoding='utf-8')
        drawn = tuple(int(v) for v in re.search(r'^RAIN = \((\d+), (\d+), (\d+), (\d+)\)', source, re.M).groups())
        self.assertEqual(drawn, materials.RAIN)

    def test_the_add_on_draws_only_with_tags_that_have_a_material(self):
        look = (ROOT / 'glass/addon/lua/nlglass/look.lua').read_text(encoding='utf-8')
        used = set(re.findall(r'surface\("(\w+)"\)', look)) | set(re.findall(r'"nlglass/(\w+)"', look))
        self.assertTrue({'clear', 'edge', 'crack', 'crush', 'craze', 'crumb'} <= used)
        for name in used - {'dust'}:
            self.assertIn(name, materials.MATERIALS)
        for vmt in (ROOT / 'glass/addon/materials/nlglass').glob('*.vmt'):
            self.assertIn(vmt.stem, materials.MATERIALS)
            self.assertIn(f'"$basetexture" "nlglass/{vmt.stem}"', vmt.read_text(encoding='utf-8'))
            self.assertIn(f'["nlglass/{vmt.stem}"]=true', look)

    def test_dust_is_a_soft_sprite_and_no_tag(self):
        self.assertNotIn('dust', tags.TAGS)
        self.assertNotIn('dust', materials.MATERIALS)
        picture = tags.dust()
        self.assertTrue((picture[..., :3] == 255).all(), 'white: its colour comes from the light')
        for edge in (picture[0], picture[-1], picture[:, 0], picture[:, -1]):
            self.assertEqual(int(edge[..., 3].max()), 0, 'nothing at the edge')
        self.assertGreater(int(picture[..., 3].max()), 150)
        self.assertEqual(len(tags.vtf('dust')), 80 + sum((128 >> m) ** 2 * 4 for m in range(8)))

    def test_the_package_holds_what_the_tools_make(self):
        """Forgetting `inputs.py import glass` after a change would ship the old look with the new geometry."""
        files = json.loads((ROOT / 'packages/glass/files.json').read_text(encoding='utf-8'))['files']
        sha = lambda data: hashlib.sha256(data).hexdigest()
        mod = 'mods/nlglass_rtx/'
        self.assertEqual(files[mod + 'materials.usda']['sha256'], sha(materials.layer().encode()), 'run materials.py and import it')
        self.assertEqual(files[mod + 'mod.usda']['sha256'], sha(materials.MOD.encode()))
        wanted = {f'materials/nlglass/{name}.vtf': name for name in [*tags.TAGS, *tags.SLOTS, 'dust']}
        for path, name in wanted.items():
            self.assertEqual(files[path]['sha256'], sha(tags.vtf(name)), 'run tags.py and import it: ' + path)
        pictures = {mod + f'textures/{value}.rtex.dds' for inputs in materials.MATERIALS.values()
                    for key, value in inputs.items() if key.endswith('_texture')}
        self.assertEqual(pictures, {p for p in files if p.startswith(mod + 'textures/')}, 'every picture a material names, and no other')
        source = {f'materials/nlglass/source/{name}.vtf' for name in
                  ('crack', 'craze', 'crumb', 'crush', 'edge', 'frost', 'pile', 'wire')}
        self.assertEqual(set(wanted) | source, {p for p in files if p.startswith('materials/')})
        plan = (ROOT / 'tools/workshop.json').read_text(encoding='utf-8')
        for path in source:
            self.assertIn('nlglass/' + path, plan)
            self.assertIn('out/inputs/glass/' + path, plan)

    def test_what_is_laid_on_glass_is_a_decal_for_the_renderer(self):
        conf = (ROOT / 'packages/runtime/layers/classic_remix_defaults.conf').read_text(encoding='utf-8')
        decals = next(line for line in conf.splitlines() if line.startswith('rtx.decalTextures'))
        for name, inputs in materials.MATERIALS.items():
            self.assertEqual('0x' + tags.texture_hash(name) in decals, bool(inputs.get('blend_enabled')), name)
        # The powder is a soft sprite: the renderer lights it from the first break on only when it knows it for a particle.
        particles = next(line for line in conf.splitlines() if line.startswith('rtx.particleTextures'))
        self.assertIn('0x' + tags.texture_hash('dust'), particles)


if __name__ == '__main__':
    unittest.main()
