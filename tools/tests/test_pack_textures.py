"""The package's textures packed into archives (tools/pack_textures.py, tools/texpack, ADR 0750)."""
import hashlib
import json
import os
import random
import re
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

TOOLS = Path(__file__).resolve().parents[1]
REPO = TOOLS.parent
sys.path.insert(0, str(TOOLS))
import pack_textures as pt  # noqa: E402

SCRATCH = REPO / 'out' / 'tmp'
MOD = 'native/root/rtx-remix/mods/some_mod/'


def dds(width, height, levels, block=16, seed=1, dxgi=98, changes=()):
    """A BC texture with a DX10 header: `levels` levels of random blocks, some of them repeated."""
    rng = random.Random(seed)
    head = bytearray(148)
    head[:4] = b'DDS '
    struct.pack_into('<7I', head, 4, 124, 0x000A1007, height, width, max(1, width // 4) * max(1, height // 4) * block, 1, levels)
    struct.pack_into('<2I4s', head, 76, 32, 4, b'DX10')
    struct.pack_into('<5I', head, 128, dxgi, 3, 0, 1, 0)
    for at, value in changes:
        struct.pack_into('<I', head, at, value)
    body = b''
    for level in range(levels):
        blocks = max(1, (max(1, width >> level) + 3) // 4) * max(1, (max(1, height >> level) + 3) // 4)
        body += b''.join(rng.randbytes(block) if n % 3 else bytes(block) for n in range(blocks))
    return bytes(head) + body


def without_top(data, block=16):
    """The same texture without its largest level, as tools/sky/drop_top_mip.py writes it."""
    height, width = struct.unpack_from('<2I', data, 12)
    top = max(1, (width + 3) // 4) * max(1, (height + 3) // 4) * block
    head = bytearray(data[:148])
    struct.pack_into('<3I', head, 12, height // 2, width // 2, top // 4)
    struct.pack_into('<I', head, 28, struct.unpack_from('<I', data, 28)[0] - 1)
    return bytes(head) + data[148 + top:]


class Case(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if os.name != 'nt':
            raise unittest.SkipTest('texpack.exe is a Windows program')
        try:
            cls.texpack = pt.find_texpack()
        except pt.TexturesError as error:
            raise unittest.SkipTest(f'texpack.exe cannot be built here: {str(error)[-200:]}')

    def setUp(self):
        SCRATCH.mkdir(parents=True, exist_ok=True)
        self.root = Path(tempfile.mkdtemp(prefix='test-pack-textures-', dir=SCRATCH))
        self.addCleanup(shutil.rmtree, self.root, ignore_errors=True)

    def package(self, files, roots=(('rtx-remix/mods/some_mod', 'replace-owned'),)):
        folder = self.root / 'package'
        listed = {}
        for rel, data in files.items():
            (folder / rel).parent.mkdir(parents=True, exist_ok=True)
            (folder / rel).write_bytes(data)
            listed[rel] = {'size': len(data), 'sha256': hashlib.sha256(data).hexdigest()}
        return folder, {'files': listed, 'root_files': [{'path': path, 'policy': policy} for path, policy in roots]}

    def unpacked(self, archive):
        out = self.root / 'unpacked'
        shutil.rmtree(out, ignore_errors=True)
        done = subprocess.run([str(self.texpack), 'unpack', str(archive), str(out)], capture_output=True, text=True)
        self.assertEqual(done.returncode, 0, done.stderr)
        return {path.relative_to(out).as_posix(): path.read_bytes() for path in out.rglob('*') if path.is_file()}


class PackTests(Case):
    def test_a_mods_textures_come_back_from_its_archive(self):
        textures = {'textures/large.dds': dds(1024, 512, 11, seed=1), 'textures/Sub/small one.DDS': dds(16, 16, 5, seed=2),
                    'one_level.dds': dds(512, 512, 1, seed=3), 'textures/huge.dds': dds(4096, 2048, 3, seed=4),
                    f'textures/{"long_" * 24}/{"name_" * 24}.dds': dds(8, 8, 2, seed=10)}   # a path that Windows calls too long
        others = {MOD + 'mod.usda': b'#usda 1.0\n', MOD + 'textures/readme.txt': b'x', 'native/root/garrysmod/addons/a/x.dds': dds(8, 8, 1)}
        folder, manifest = self.package({**{MOD + name: data for name, data in textures.items()}, **others})
        cache = self.root / 'cache'
        done = pt.pack(folder, manifest, self.texpack, cache)
        self.assertEqual((done['textures'], done['archives'], done['loose']), (5, [MOD + pt.ARCHIVE], []))
        self.assertEqual(set(manifest['files']), {*others, MOD + pt.ARCHIVE})
        self.assertEqual({path.relative_to(folder).as_posix() for path in folder.rglob('*') if path.is_file()}, set(manifest['files']))
        archive = folder / MOD / pt.ARCHIVE
        info = manifest['files'][MOD + pt.ARCHIVE]
        self.assertEqual((info['size'], info['sha256']), (archive.stat().st_size, pt.sha256_file(archive)))
        back = self.unpacked(archive)
        self.assertIn(b'ADR 0750', back.pop('textures-1.usda'))
        self.assertEqual(back, textures)

        # The same files give the same bytes, from the cache and without it.
        first = archive.read_bytes()
        for where in (cache, None):
            shutil.rmtree(folder)
            folder, manifest = self.package({MOD + name: data for name, data in textures.items()})
            pt.pack(folder, manifest, self.texpack, where)
            self.assertEqual((folder / MOD / pt.ARCHIVE).read_bytes(), first)
        self.assertEqual(manifest['files'], {MOD + pt.ARCHIVE: info})

    def test_what_others_write_or_open_stays_a_file(self):
        mods = 'native/root/rtx-remix/mods/'
        files = {mods + '~gmod_topbr/textures/a.dds': dds(8, 8, 1), mods + 'unknown/a.dds': dds(8, 8, 1),
                 mods + 'nlglass_rtx/textures/crumb.a.rtex.dds': dds(8, 8, 2, seed=5), mods + 'nlglass_rtx/textures/pile.a.rtex.dds': dds(8, 8, 2, seed=6),
                 mods + 'rtx_water/textures/spray_a.dds': dds(8, 8, 2, seed=7)}
        folder, manifest = self.package(files, (('rtx-remix/mods/~gmod_topbr', 'create-only'), ('rtx-remix/mods/nlglass_rtx', 'replace-owned'),
                                                ('rtx-remix/mods/rtx_water', 'replace-owned')))
        pt.pack(folder, manifest, self.texpack)
        self.assertEqual(set(files) - set(manifest['files']), {mods + 'nlglass_rtx/textures/pile.a.rtex.dds'})
        self.assertEqual(set(manifest['files']) - set(files), {mods + 'nlglass_rtx/textures-1.usdz'})

    def test_a_file_that_the_renderer_reads_only_loose_stays(self):
        cube = dds(8, 8, 1, changes=[(112, 0xFE00)])
        array = dds(8, 8, 1, changes=[(140, 6)])
        odd = dds(8, 8, 1) + b'more'
        folder, manifest = self.package({MOD + 'cube.dds': cube, MOD + 'array.dds': array, MOD + 'odd.dds': odd, MOD + 'no.dds': b'not a texture',
                                         MOD + 'plain.dds': dds(8, 8, 1)})
        done = pt.pack(folder, manifest, self.texpack)
        self.assertEqual(sorted(done['loose']), [MOD + name for name in ('array.dds', 'cube.dds', 'no.dds', 'odd.dds')])
        self.assertEqual(done['textures'], 1)
        self.assertEqual((folder / MOD / 'cube.dds').read_bytes(), cube)

    def test_the_low_tiers_sky_is_left_out_only_when_it_is_the_large_one(self):
        stars, nebula = dds(256, 256, 9, seed=8), dds(256, 128, 9, seed=9)
        other = bytearray(without_top(nebula))
        other[-1] ^= 1
        sky = pt.SKY
        folder, manifest = self.package({sky + 'stars.dds': stars, sky + 'stars_4096.dds': without_top(stars), sky + 'nebula.dds': nebula,
                                         sky + 'nebula_4096.dds': bytes(other), sky + 'CREDITS.txt': b'x'})
        done = pt.pack(folder, manifest, self.texpack)
        self.assertEqual(done['left_out'], [sky + 'stars_4096.dds'])
        self.assertEqual(set(manifest['files']), {sky + 'CREDITS.txt', sky + pt.ARCHIVE})
        self.assertEqual(set(self.unpacked(folder / sky / pt.ARCHIVE)), {'textures-1.usda', 'stars.dds', 'nebula.dds', 'nebula_4096.dds'})
        self.assertFalse(pt.is_small_copy(stars, without_top(stars)))
        self.assertFalse(pt.is_small_copy(without_top(stars)[:-16], stars))

    def test_a_damaged_archive_is_noticed(self):
        listed = self.root / 'list.txt'
        texture = self.root / 'a.dds'
        texture.write_bytes(dds(256, 256, 9))
        listed.write_text(f'a.dds\t{texture}\n', encoding='utf-8')
        archive = self.root / 'a.usdz'
        subprocess.run([str(self.texpack), 'pack', str(listed), str(archive)], check=True, capture_output=True)
        verify = [str(self.texpack), 'verify', str(archive), str(listed)]
        self.assertEqual(subprocess.run(verify, capture_output=True).returncode, 0)
        data = bytearray(archive.read_bytes())
        data[len(data) // 2] ^= 1
        archive.write_bytes(data)
        self.assertEqual(subprocess.run(verify, capture_output=True).returncode, 1)
        texture.unlink()
        self.assertEqual(subprocess.run([str(self.texpack), 'pack', str(listed), str(self.root / 'b.usdz')], capture_output=True).returncode, 1)
        self.assertFalse((self.root / 'b.usdz').exists() or (self.root / 'b.usdz.partial').exists())


class SourceTests(unittest.TestCase):
    def test_every_texture_that_code_names_stays_a_file(self):
        """A program that opens a mod's texture by its name finds nothing in an archive. So each name of a packed texture is
        looked for in the Lua and C++ of this repository; the mods' own USD layers are the renderer's to read."""
        names = {}
        for index in (REPO / 'packages').glob('*/files.json'):
            for rel in json.loads(index.read_text(encoding='utf-8'))['files']:
                if rel.lower().endswith('.dds') and ('/mods/' in '/' + rel or index.parent.name in ('blood-overhaul-rtx', 'hl2-pbr-rtx')):
                    names.setdefault(rel.rsplit('/', 1)[1].lower(), set()).add(rel)
        self.assertGreater(len(names), 400)
        listed = subprocess.run(['git', 'ls-files', '*.lua', '*.cpp', '*.h', '*.hpp', '*.inl'], cwd=REPO, capture_output=True, text=True).stdout.splitlines()
        named = {}
        for source in listed:
            path = REPO / source
            if '/tests/' in source or source.startswith(('tools/', 'skills/', 'third_party/')) or not path.is_file():
                continue
            for name in re.findall(rb'[\w.@ \-]+\.dds', path.read_bytes().lower()):
                if name.decode() in names:
                    named.setdefault(name.decode(), source)
        self.assertIn('crumb.a.rtex.dds', named)            # glass/native/grain_view.cpp
        self.assertIn('spray_a.dds', named)                 # the water's module
        kept = set()
        for rel in (rel for found in names.values() for rel in found):
            inside = rel[rel.index('/mods/') + 6:] if '/mods/' in rel else rel[5:] if rel.startswith('mods/') else rel
            mod, name = inside.split('/', 1)
            if any(pt.fnmatch.fnmatchcase(name.lower(), pattern) for pattern in pt.LOOSE.get(mod.lower(), ())):
                kept.add(name.rsplit('/', 1)[-1].lower())
        self.assertEqual({name: source for name, source in named.items() if name not in kept}, {},
                         'code opens these textures as files: add them to LOOSE in tools/pack_textures.py, or read them through the renderer')

    def test_the_package_is_packed_and_its_inputs_count(self):
        import publish_workshop as pw
        self.assertTrue(json.loads((REPO / 'tools' / 'workshop.json').read_text(encoding='utf-8'))['package']['pack_textures'])
        for rel in ('tools/pack_textures.py', 'tools/texpack', 'third_party/zstd'):
            self.assertIn(rel, pw.REPO_INPUTS)

    def test_the_vendored_zstd_is_its_release(self):
        """The commit and version that this copy and the renderer's build name are one."""
        readme = (REPO / 'third_party' / 'zstd' / 'README.md').read_text(encoding='utf-8')
        header = (REPO / 'third_party' / 'zstd' / 'lib' / 'zstd.h').read_text(encoding='utf-8')
        version = '.'.join(re.search(rf'#define ZSTD_VERSION_{part}\s+(\d+)', header)[1] for part in ('MAJOR', 'MINOR', 'RELEASE'))
        self.assertIn(f'`v{version}`', readme)
        clone = json.loads((REPO / 'runtime' / 'base.json').read_text(encoding='utf-8'))['clones']['submodules/zstd']
        self.assertIn(clone['commit'], readme)


if __name__ == '__main__':
    unittest.main()
