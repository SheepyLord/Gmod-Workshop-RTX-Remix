"""Texture archives for a Remix mod (ADR 0340): the content-pack skill's packer and pack checker."""
import contextlib
import io
import os
import random
import struct
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
SCRATCH = REPO / 'out' / 'tmp'  # AGENTS.md rule 9, whatever TEMP says
SCRATCH.mkdir(parents=True, exist_ok=True)
SCRIPTS = REPO / 'skills' / 'workshop-content-pack' / 'scripts'
sys.path.insert(0, str(SCRIPTS))
import check_pack  # noqa: E402
import texture_archives as ta  # noqa: E402

MOD_USDA = '#usda 1.0\n(\n    subLayers = [\n        @./materials.usda@\n    ]\n)\n'


def materials(*textures):
    lines = ['#usda 1.0', '', 'over "RootNode"', '{', '    over "Looks"', '    {']
    for index, texture in enumerate(textures):
        lines += ['        over "mat_%016X"' % (0x1000 + index), '        {', '            over "Shader"',
                  '            {', '                asset inputs:diffuse_texture = @%s@' % texture, '            }',
                  '        }']
    lines += ['    }', '}', '']
    return '\n'.join(lines)


def write(path: Path, data):
    path.parent.mkdir(parents=True, exist_ok=True)
    if isinstance(data, str):
        data = data.encode('utf-8')
    path.write_bytes(data)
    return data


def dds(size: int, seed: int) -> bytes:
    rng = random.Random(seed)
    return b'DDS ' + bytes(rng.getrandbits(8) for _ in range(size - 4))


class Scratch(unittest.TestCase):
    def setUp(self):
        self.scratch = tempfile.TemporaryDirectory(dir=SCRATCH)
        self.root = Path(self.scratch.name)

    def tearDown(self):
        self.scratch.cleanup()

    def mod(self, textures: dict, name='mymod', extra=None):
        """A mod folder: mod.usda, materials.usda naming each texture, the textures, and extra files."""
        folder = self.root / name
        write(folder / 'mod.usda', MOD_USDA)
        write(folder / 'materials.usda', materials(*('./' + rel for rel in textures)))
        for rel, data in textures.items():
            write(folder / rel, data)
        for rel, data in (extra or {}).items():
            write(folder / rel, data)
        return folder


class PackTests(Scratch):
    def test_textures_go_into_a_usdz_the_runtime_reads_where_they_lie(self):
        textures = {'a.dds': dds(5000, 1), 'textures/b.dds': dds(70000, 2), 'textures/C.DDS': dds(100, 3)}
        mod = self.mod(textures, extra={'readme.png': b'\x89PNG....'})
        out = self.root / 'packed'
        summary = ta.pack(str(mod), str(out))
        self.assertEqual(summary['textures'], 3)
        self.assertEqual(summary['other_files'], 3)
        self.assertEqual([a['file'] for a in summary['archives']], ['textures-1.usdz'])
        self.assertEqual(sorted(p.relative_to(out).as_posix() for p in out.rglob('*') if p.is_file()),
                         ['materials.usda', 'mod.usda', 'readme.png', 'textures-1.usdz'])
        self.assertEqual((out / 'readme.png').read_bytes(), b'\x89PNG....')
        archive = out / 'textures-1.usdz'
        with zipfile.ZipFile(archive) as zf:
            # The USDZ specification: a USD layer first, every member stored.
            self.assertEqual(zf.namelist()[0], 'textures-1.usda')
            self.assertTrue(zf.read('textures-1.usda').startswith(b'#usda 1.0'))
            self.assertEqual({info.compress_type for info in zf.infolist()}, {zipfile.ZIP_STORED})
            self.assertIsNone(zf.testzip())
            self.assertEqual(sorted(zf.namelist()[1:]), ['a.dds', 'textures/C.DDS', 'textures/b.dds'])
        members, skipped = ta.read(str(archive))
        self.assertEqual(skipped, [])
        self.assertEqual(sorted(members), ['a.dds', 'textures-1.usda', 'textures/b.dds', 'textures/c.dds'])
        data = archive.read_bytes()
        for rel, content in textures.items():
            member = members[ta.key(rel)]
            self.assertEqual(member.data % 64, 0, rel)
            self.assertEqual(data[member.data:member.data + member.size], content, rel)
        self.assertEqual(ta.verify(str(out), str(mod))[0], [])

    def test_a_large_mod_is_cut_into_archives_by_size(self):
        textures = {'t%02d.dds' % i: dds(400 << 10, i) for i in range(6)}
        mod = self.mod(textures)
        out = self.root / 'packed'
        summary = ta.pack(str(mod), str(out), max_bytes=1 << 20)
        self.assertEqual([(a['file'], a['textures']) for a in summary['archives']],
                         [('textures-1.usdz', 2), ('textures-2.usdz', 2), ('textures-3.usdz', 2)])
        for archive in summary['archives']:
            self.assertLessEqual(archive['bytes'], 1 << 20)
        found, problems = ta.archived(str(out))
        self.assertEqual(problems, [])
        self.assertEqual(sorted(found), sorted(textures))
        self.assertEqual(ta.verify(str(out), str(mod))[0], [])
        # A file larger than the size goes alone.
        mod2 = self.mod({'big.dds': dds(3 << 20, 9), 'small.dds': dds(1000, 10)}, name='mod2')
        summary = ta.pack(str(mod2), str(self.root / 'packed2'), max_bytes=1 << 20)
        self.assertEqual([a['textures'] for a in summary['archives']], [1, 1])

    def test_archives_are_searched_in_natural_order(self):
        names = ['textures-10.usdz', 'textures-2.usdz', 'textures-1.usdz']
        self.assertEqual(sorted(names, key=ta.natural), ['textures-1.usdz', 'textures-2.usdz', 'textures-10.usdz'])

    def test_the_key_is_the_runtimes(self):
        self.assertEqual(ta.key('Textures\\Wall_A.DDS'), 'textures/wall_a.dds')
        self.assertEqual(ta.key('./textures/./a.dds'), 'textures/a.dds')
        self.assertEqual(ta.key('/a.dds'), 'a.dds')
        self.assertEqual(ta.key('../a.dds'), '../a.dds')

    def test_verify_finds_a_changed_byte(self):
        mod = self.mod({'a.dds': dds(5000, 4)})
        out = self.root / 'packed'
        ta.pack(str(mod), str(out))
        archive = out / 'textures-1.usdz'
        member = ta.read(str(archive))[0]['a.dds']
        data = bytearray(archive.read_bytes())
        data[member.data + 100] ^= 0xFF
        archive.write_bytes(bytes(data))
        problems = ta.verify(str(out), str(mod))[0]
        self.assertTrue(any('does not match its CRC' in p for p in problems), problems)
        self.assertTrue(any('a.dds differs' in p for p in problems), problems)

    def test_pack_refuses(self):
        mod = self.mod({'a.dds': dds(100, 5)})
        busy = self.root / 'busy'
        write(busy / 'x.txt', 'x')
        cases = {
            'an output that is not empty': (mod, busy),
            'an output inside the mod': (mod, mod / 'out'),
            'a mod inside the output': (mod, self.root),
        }
        for what, (source, out) in cases.items():
            with self.subTest(what), self.assertRaises(ta.PackError):
                ta.pack(str(source), str(out))
        # (Two names that differ in case alone cannot both be files on Windows' file systems.)
        for what, files in {
                'a name that is not ASCII': {'纹理.dds': dds(10, 1)},
                'a file named like the archives': {'a.dds': dds(10, 1), 'textures-1.usdz': b'PK'},
        }.items():
            folder = self.root / ('m' + str(abs(hash(what))))
            for rel, data in files.items():
                write(folder / rel, data)
            with self.subTest(what), self.assertRaises(ta.PackError):
                ta.pack(str(folder), str(self.root / ('o' + str(abs(hash(what))))))
        (self.root / 'empty').mkdir()
        with self.assertRaises(ta.PackError):
            ta.pack(str(self.root / 'empty'), str(self.root / 'empty-out'))
        self.assertFalse((self.root / 'empty-out').exists())

    def test_read_takes_an_archive_as_the_runtime_does(self):
        mod = self.mod({'a.dds': dds(100, 6)})
        out = self.root / 'packed'
        ta.pack(str(mod), str(out))
        good = (out / 'textures-1.usdz').read_bytes()
        end = good.rindex(b'PK\x05\x06')
        cases = {
            'ZIP64 entry counts': good[:end + 8] + b'\xff\xff\xff\xff' + good[end + 12:],
            'several disks': good[:end + 4] + b'\x01\x00' + good[end + 6:],
            'a file cut short': good[:end - 10],
            'no zip at all': b'DDS ' * 64,
        }
        for what, data in cases.items():
            path = self.root / 'case.usdz'
            path.write_bytes(data)
            with self.subTest(what), self.assertRaises(ta.ArchiveError):
                ta.read(str(path))
        # A compressed member is left out, as the runtime leaves it out.
        path = self.root / 'deflated.usdz'
        with zipfile.ZipFile(path, 'w', zipfile.ZIP_DEFLATED) as zf:
            zf.writestr('packed.dds', dds(1000, 7))
            zf.writestr(zipfile.ZipInfo('stored.dds'), dds(1000, 8), compress_type=zipfile.ZIP_STORED)
        members, skipped = ta.read(str(path))
        self.assertEqual(sorted(members), ['stored.dds'])
        self.assertEqual(skipped, [('packed.dds', 'compressed')])

    def test_cli(self):
        mod = self.mod({'a.dds': dds(100, 11)})
        out = self.root / 'packed'
        stdout = io.StringIO()
        with contextlib.redirect_stdout(stdout):
            self.assertEqual(ta.main(['pack', str(mod), '--out', str(out)]), 0)
            self.assertEqual(ta.main(['verify', str(out), '--against', str(mod)]), 0)
            self.assertEqual(ta.main(['list', str(out / 'textures-1.usdz')]), 0)
        self.assertIn('1 textures in 1 archives', stdout.getvalue())
        self.assertIn('0 problems', stdout.getvalue())
        with contextlib.redirect_stderr(io.StringIO()):
            self.assertEqual(ta.main(['pack', str(mod), '--out', str(out)]), 1)


class CheckPackTests(Scratch):
    def check(self, folder):
        report = check_pack.Report()
        stdout = io.StringIO()
        with contextlib.redirect_stdout(stdout):
            check_pack.check_mod(report, str(folder), [])
        return report, stdout.getvalue()

    def test_archived_textures_are_present(self):
        mod = self.mod({'a.dds': dds(100, 12), 'textures/b.dds': dds(100, 13)})
        out = self.root / 'packed'
        ta.pack(str(mod), str(out))
        report, text = self.check(out)
        self.assertEqual(report.errors, 0, text)
        self.assertEqual(report.warnings, 0, text)
        self.assertIn('2 textures in 1 texture archives, 2 of them referenced', text)
        self.assertIn('2 textures', text)

    def test_a_texture_in_no_archive_is_missing(self):
        mod = self.mod({'a.dds': dds(100, 14), 'b.dds': dds(100, 15)})
        out = self.root / 'packed'
        ta.pack(str(mod), str(out))
        write(out / 'materials.usda', materials('./a.dds', './b.dds', './c.dds'))
        report, text = self.check(out)
        self.assertEqual(report.errors, 1, text)
        self.assertIn('c.dds, which is missing', text)

    def test_unreferenced_archived_textures_are_counted(self):
        mod = self.mod({'a.dds': dds(100, 16)}, extra={'spare.dds': dds(100, 17)})
        out = self.root / 'packed'
        ta.pack(str(mod), str(out))
        report, text = self.check(out)
        self.assertEqual(report.errors, 0, text)
        self.assertIn('1 textures in the archives that no layer references', text)


if __name__ == '__main__':
    unittest.main()
