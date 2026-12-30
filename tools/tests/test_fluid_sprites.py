"""The list of the game's own pictures of fire and smoke (tools/fluid_sprites.py), made from a small install that is made here. See test_fluid_sprites.py.md."""
import contextlib
import io
from pathlib import Path
import re
import struct
import sys
import tempfile
import unittest

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'tools'))
import fluid_sprites as tool  # noqa: E402
try:
    import xxhash
except ImportError:
    xxhash = None


def vpk(files, preload=0):
    """A version 2 archive with the files in its own body, `preload` bytes of each in the directory."""
    tree, body, folders = bytearray(), bytearray(), {}
    for path, data in files.items():
        folder, _, name = path.rpartition('/')
        stem, _, kind = name.rpartition('.')
        folders.setdefault(kind, {}).setdefault(folder or ' ', []).append((stem, data))
    for kind, below in folders.items():
        tree += kind.encode() + b'\0'
        for folder, entries in below.items():
            tree += folder.encode() + b'\0'
            for stem, data in entries:
                first, rest = data[:preload], data[preload:]
                tree += stem.encode() + b'\0' + struct.pack('<IHHIIH', 0, len(first), 0x7FFF, len(body), len(rest), 0xFFFF) + first
                body += rest
            tree += b'\0'
        tree += b'\0'
    tree += b'\0'
    return struct.pack('<IIIIIII', 0x55AA1234, 2, len(tree), len(body), 0, 0, 0) + tree + body


def vtf(pixels, frames=1):
    """A 4x4 RGBA8888 picture without alpha, VTF 7.2, one mip."""
    header = struct.pack('<4sIIIHHIHH', b'VTF\0', 7, 2, 80, 4, 4, 0, frames, 0).ljust(52, b'\0') + struct.pack('<iBiBBH', 0, 1, -1, 0, 0, 1)
    return header.ljust(80, b'\0') + b''.join(bytes(p) * 16 for p in pixels)


def pcf(systems):
    """{name: (material, [children])} as a particle file (DMX, binary 2)."""
    names = ['DmeElement', 'particleSystemDefinitions', 'name', 'DmeParticleSystemDefinition', 'material', 'children', 'DmeParticleChild', 'child', 'radius', 'color']
    order = list(systems)
    elements = [('DmeElement', 'untitled', {'particleSystemDefinitions': ('elements', [1 + i for i in range(len(order))])})]
    children, links = [], {}
    for name in order:
        links[name] = []
        for child in systems[name][1]:
            links[name].append(1 + len(order) + len(children))
            children.append(('DmeParticleChild', child, {'child': ('element', 1 + order.index(child))}))
    for name in order:
        elements.append(('DmeParticleSystemDefinition', name, {'radius': ('float', 5.0), 'material': ('string', systems[name][0]), 'children': ('elements', links[name]), 'color': ('color', b'\1\2\3\4')}))
    elements += children
    out = bytearray(b'<!-- dmx encoding binary 2 format pcf 1 -->\n\0' + struct.pack('<H', len(names)) + b''.join(n.encode() + b'\0' for n in names) + struct.pack('<i', len(elements)))
    for kind, name, _ in elements:
        out += struct.pack('<H', names.index(kind)) + name.encode() + b'\0' + bytes(16)
    for _, _, fields in elements:
        out += struct.pack('<i', len(fields))
        for name, (kind, value) in fields.items():
            out += struct.pack('<H', names.index(name))
            if kind == 'elements':
                out += struct.pack('<Bi', 15, len(value)) + b''.join(struct.pack('<i', v) for v in value)
            elif kind == 'element':
                out += struct.pack('<Bi', 1, value)
            elif kind == 'string':
                out += struct.pack('<B', 5) + value.encode() + b'\0'
            elif kind == 'float':
                out += struct.pack('<Bf', 3, value)
            else:
                out += struct.pack('<B', 8) + value
    return bytes(out)


def vmt(texture):
    return f'"SpriteCard"\n{{\n\t//$basetexture "not/this"\n\t"$basetexture" "{texture}"\n\t$basetexture2 "nor/this"\n}}\n'.encode()


class ReadersTests(unittest.TestCase):
    def test_a_system_draws_what_its_children_draw(self):
        systems = tool.particle_systems(pcf({'Fire_A': ('Effects\\Flame.vmt', ['smoke']), 'smoke': ('particle/smoke1', ['Fire_A'])}))
        self.assertEqual(systems['fire_a'], {'material': 'effects/flame', 'children': ['smoke']})
        self.assertEqual(tool.drawn_by(systems, 'fire_a'), {'effects/flame', 'particle/smoke1'})  # (a circle ends)
        self.assertEqual(tool.drawn_by(systems, 'nobody'), set())

    def test_another_encoding_is_refused(self):
        with self.assertRaisesRegex(ValueError, 'encoding'):
            tool.particle_systems(b'<!-- dmx encoding binary 5 format pcf 2 -->\n\0')

    @unittest.skipUnless(xxhash, 'xxhash is not installed')
    def test_the_first_sizes_of_a_picture(self):
        """Some files make the game begin with a smaller size (docs/RESEARCH.md): 256 x 128 with all its sizes, two frames, of which 256, 128 and 64 wide are listed."""
        sizes = [(max(1, 256 >> m), max(1, 128 >> m)) for m in range(9)]
        body = b''.join(bytes([16 * m + f, 0, 0, 255]) * (w * h) for m, (w, h) in reversed(list(enumerate(sizes))) for f in range(2))
        header = struct.pack('<4sIIIHHIHH', b'VTF\0', 7, 2, 80, 256, 128, 0x2000, 2, 0).ljust(52, b'\0') + struct.pack('<iBiBBH', 0, len(sizes), -1, 0, 0, 1)
        expected = [f'0x{xxhash.xxh64_intdigest(bytes([0, 0, 16 * m + f, 255]) * (sizes[m][0] * sizes[m][1])):016x}' for m in range(3) for f in range(2)]
        self.assertEqual(tool.upload_hashes(header.ljust(80, b'\0') + body), expected)

    def test_a_materials_picture(self):
        self.assertEqual(tool.picture_of(vmt('Effects\\Fire_Cloud1')), 'effects/fire_cloud1')
        self.assertIsNone(tool.picture_of(b'"UnlitGeneric" { "$color" "1" }'))


@unittest.skipUnless(xxhash, 'xxhash is not installed')
class InstallTests(unittest.TestCase):
    def setUp(self):
        scratch = REPO / 'out/tmp'
        scratch.mkdir(parents=True, exist_ok=True)
        self.folder = tempfile.TemporaryDirectory(dir=scratch)
        self.addCleanup(self.folder.cleanup)
        self.game = Path(self.folder.name)
        (self.game / 'garrysmod/particles').mkdir(parents=True)
        (self.game / 'sourceengine').mkdir()
        fire = pcf({'fire_large_01': ('fx/flame', ['fire_glow', 'fire_sparks']), 'fire_glow': ('fx/glow', []), 'fire_sparks': ('fx/spark', []), 'water_thing': ('fx/drop', [])})
        empty = pcf({})
        own = {'particles/burning_fx.pcf': empty, 'particles/train_steam.pcf': empty, 'particles/rocket_fx.pcf': empty, 'materials/fx/flame.vmt': vmt('fx/flame'),
               'materials/fx/flame.vtf': vtf([(1, 2, 3, 9)])}
        older = {'particles/fire_01.pcf': pcf({}), 'materials/fx/flame.vtf': vtf([(7, 7, 7, 7)]), 'materials/fx/glow.vmt': vmt('fx/glow'), 'materials/fx/glow.vtf': vtf([(4, 5, 6, 9), (7, 8, 9, 9)], 2),
                 'materials/fx/spark.vmt': vmt('fx/spark'), 'materials/fx/spark.vtf': vtf([(0, 0, 0, 0)]), 'materials/effects/fire_cloud1.vmt': vmt('effects/nowhere'),
                 'materials/particle/fire.vmt': vmt('fx/flame'), 'materials/sprites/smoke.vmt': vmt('sprites/smoke'), 'materials/sprites/smoke.vtf': vtf([(20, 30, 40, 0)])}
        (self.game / 'garrysmod/garrysmod_dir.vpk').write_bytes(vpk(own, preload=5))
        (self.game / 'sourceengine/hl2_misc_dir.vpk').write_bytes(vpk(older))
        (self.game / 'garrysmod/particles/fire_01.pcf').write_bytes(fire)  # a loose file comes before those in archives
        self.out = self.game / 'sprites.lua'

    def run_tool(self, *arguments):
        said = io.StringIO()
        with contextlib.redirect_stdout(said), contextlib.redirect_stderr(said):
            code = tool.main(['--game', str(self.game), '--out', str(self.out), *arguments])
        return code, said.getvalue()

    def test_the_list(self):
        code, said = self.run_tool()
        self.assertEqual(code, 0, said)
        text = self.out.read_text(encoding='utf-8')
        # The renderer hashes the picture as the game uploads it: blue, green, red and a zero where there is no alpha.
        expected = [f'0x{xxhash.xxh64_intdigest(bytes((b, g, r, 0)) * 16):016x}' for r, g, b in ((1, 2, 3), (4, 5, 6), (7, 8, 9), (20, 30, 40))]
        systems, effects = text.split('    effects = {')
        self.assertEqual(set(re.findall(r'"(0x[0-9a-f]{16})"', systems)), set(expected[:3]))
        self.assertEqual(re.findall(r'"(0x[0-9a-f]{16})"', effects), expected[3:])  # (what the systems draw as well is not in it)
        self.assertIn('-- fx/flame', text)
        self.assertNotIn('spark', text)
        self.assertNotIn('drop', text)
        self.assertIn('effects/fire_cloud1', said)  # (named, and without a picture)
        self.assertEqual(self.run_tool('--check'), (0, 'sprites.lua: current\n'))
        self.out.write_text(text.replace(expected[0], '0x' + '0' * 16), encoding='utf-8')
        self.assertEqual(self.run_tool('--check')[0], 1)

    def test_the_systems(self):
        code, said = self.run_tool('--systems')
        self.assertEqual(code, 0)
        self.assertIn('particles/fire_01.pcf\tfire_large_01\tfx/flame fx/glow fx/spark', said)
        self.assertFalse(self.out.exists())

    def test_an_install_without_the_files(self):
        (self.game / 'garrysmod/garrysmod_dir.vpk').unlink()
        code, said = self.run_tool()
        self.assertEqual(code, 1)
        self.assertIn('burning_fx.pcf', said)


class ShippedListTests(unittest.TestCase):
    def test_it_holds_hashes_and_names_only(self):
        text = tool.OUTPUT.read_text(encoding='utf-8')
        hashes = re.findall(r'"(0x[0-9a-f]{16})"', text)
        self.assertGreater(len(hashes), 40)
        self.assertEqual(len(hashes), len(set(hashes)))
        self.assertLessEqual(len(hashes), tool.MOST)
        for line in text.splitlines():
            self.assertRegex(line, r'^(--.*|return \{|\}|    (systems|effects) = \{|    \},|        -- [\w/-]+|        ("0x[0-9a-f]{16}", ?)+)$')

    def test_the_renderer_draws_most_of_them_as_particles_already(self):
        """The runtime's list of the game's particle pictures was read in the running game: a hash that is in both was worked out right."""
        listed = (REPO / 'packages/runtime/layers/classic_remix_defaults.conf').read_text(encoding='utf-8').lower()
        both = [h for h in re.findall(r'"(0x[0-9a-f]{16})"', tool.OUTPUT.read_text(encoding='utf-8')) if h in listed]
        self.assertGreaterEqual(len(both), 24)


if __name__ == '__main__':
    unittest.main()
