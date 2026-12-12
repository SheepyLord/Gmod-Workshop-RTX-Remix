"""tools/package_layout.py: the two package layouts (ADR 0391), as the loader reads them."""
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

TOOLS = Path(__file__).resolve().parents[1]
REPO = TOOLS.parent
sys.path.insert(0, str(TOOLS))
import package_layout as pl  # noqa: E402

PREFIX = 'data_static/native-loader-package/'


class NamesTests(unittest.TestCase):
    def test_layout_2_names(self):
        self.assertEqual(pl.archive_name('native/manifest.json', 'pack'), PREFIX + 'pack/manifest.json')
        self.assertEqual(pl.archive_name('native/payload/runtime/d3d9.dll', 'pack'), PREFIX + 'pack/payload/runtime/d3d9.dll.dat')
        self.assertEqual(pl.archive_name('native/root/rtx-remix/mods/m/T.dds', 'pack'), PREFIX + 'pack/root/rtx-remix/mods/m/T.dds.dat')
        for bad in ('lua/autorun/a.lua', 'native/', 'nativeX/a'):
            with self.assertRaises(pl.LayoutError, msg=bad):
                pl.archive_name(bad, 'pack')

    def test_a_manifest_in_either_layout(self):
        # As nl::manifest::manifest_name: ASCII case aside, one folder directly under the prefix.
        for name in ('native/manifest.json', 'NATIVE/Manifest.json', PREFIX + 'pack/manifest.json',
                     'Data_Static/Native-Loader-Package/Pack/MANIFEST.JSON'):
            self.assertTrue(pl.is_manifest(name), name)
        for name in (PREFIX + 'manifest.json', PREFIX + 'a/b/manifest.json', PREFIX + 'a/manifest.json.dat',
                     'data_static/native-loader/packages/1.json', 'lua/native/manifest.json'):
            self.assertFalse(pl.is_manifest(name), name)

    def test_only_ascii_letters_fold(self):
        self.assertEqual(pl.fold('NATIVE/Ä.DLL'), 'native/Ä.dll')


class PresentTests(unittest.TestCase):
    PACKAGE = [PREFIX + 'pack/manifest.json', PREFIX + 'pack/payload/runtime/d3d9.dll.dat',
               PREFIX + 'pack/root/rtx-remix/mods/m/mod.usda.dat']

    def test_layout_1_and_ordinary_archives_present_every_name(self):
        names = ['native/manifest.json', 'native/payload/x.dll', 'lua/autorun/a.lua']
        self.assertEqual(pl.present(names), (pl.NATIVE, None, {n: n for n in names}))
        names = ['lua/autorun/a.lua', PREFIX + 'pack/root/x.dat']  # no manifest: not a package, nothing to refuse
        self.assertEqual(pl.present(names), (pl.NATIVE, None, {n: n for n in names}))

    def test_layout_2_presents_its_folder_under_layout_1s_names(self):
        layout, folder, presented = pl.present(['lua/autorun/notice.lua', *self.PACKAGE, 'materials/n/notice.png'])
        self.assertEqual((layout, folder), (pl.VANILLA, 'pack'))
        self.assertEqual(presented, {'native/manifest.json': self.PACKAGE[0], 'native/payload/runtime/d3d9.dll': self.PACKAGE[1],
                                     'native/root/rtx-remix/mods/m/mod.usda': self.PACKAGE[2]})
        # The folder keeps its stored spelling; case aside, it is the same folder.
        layout, folder, presented = pl.present([PREFIX + 'Pack/manifest.json', PREFIX + 'pack/root/a/b.DDS.dat'])
        self.assertEqual(folder, 'Pack')
        self.assertIn('native/root/a/b.DDS', presented)

    def test_what_the_loader_refuses(self):
        cases = {
            'both package layouts': [['native/manifest.json', *self.PACKAGE],
                                     ['native/manifest.json', PREFIX + 'pack/root/x.dat'],
                                     [*self.PACKAGE, 'native/readme.txt']],
            '2 package manifests': [[*self.PACKAGE, PREFIX + 'other/manifest.json']],
            'ends in .dat': [[*self.PACKAGE, PREFIX + 'pack/root/x.dds'], [*self.PACKAGE, PREFIX + 'pack/root/manifest.json'],
                             [*self.PACKAGE, PREFIX + 'pack/.dat'], [*self.PACKAGE, PREFIX + 'pack/root/.dat']],
            "outside the package's folder pack/": [[*self.PACKAGE, PREFIX + 'other/x.dat'], [*self.PACKAGE, PREFIX + 'x.dat']],
            'already stands for': [[*self.PACKAGE, PREFIX + 'pack/manifest.json.dat']],
        }
        for part, lists in cases.items():
            for names in lists:
                with self.assertRaisesRegex(pl.LayoutError, part.replace('.', r'\.'), msg=names):
                    pl.present(names)

    def test_the_folder_is_the_manifests_id(self):
        pl.check_folder(None, 'anything')
        pl.check_folder('Pack', 'pack')
        for ident in ('other', None, 7):
            with self.assertRaisesRegex(pl.LayoutError, "not named after its manifest's id", msg=ident):
                pl.check_folder('pack', ident)


class VanillaChecksTests(unittest.TestCase):
    def test_names_off_the_whitelist_and_large_files_are_refused(self):
        ok = [(PREFIX + 'pack/manifest.json', 10), (PREFIX + 'pack/payload/a.dll.dat', pl.MAX_FILE_BYTES),
              ('lua/autorun/client/notice.lua', 5), ('materials/n/notice.png', 5)]
        self.assertEqual(pl.check_vanilla(ok), [])
        with self.assertRaisesRegex(pl.LayoutError, "whitelist refuses.*native/manifest.json"):
            pl.check_vanilla([*ok, ('native/manifest.json', 1)])
        with self.assertRaisesRegex(pl.LayoutError, 'over 2,000,000,000 bytes'):
            pl.check_vanilla([*ok, (PREFIX + 'pack/payload/b.dll.dat', pl.MAX_FILE_BYTES + 1)])

    def test_data_past_4_gib_is_a_warning(self):
        entries = [(PREFIX + f'pack/payload/{n}.dat', 1_500_000_000) for n in range(3)]
        warnings = pl.check_vanilla(entries)
        self.assertEqual(len(warnings), 1)
        self.assertIn('past 4 GiB', warnings[0])
        self.assertEqual(pl.check_vanilla(entries[:2]), [])


class FolderTests(unittest.TestCase):
    def setUp(self):
        (REPO / 'out' / 'tmp').mkdir(parents=True, exist_ok=True)
        self.dir = Path(tempfile.mkdtemp(prefix='test-package-layout-', dir=REPO / 'out' / 'tmp'))

    def tearDown(self):
        shutil.rmtree(self.dir, ignore_errors=True)

    def write(self, rel, data=b'x'):
        path = self.dir / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)

    def test_a_layout_1_folder_becomes_layout_2_by_renames(self):
        files = {'native/manifest.json': b'{"id": "pack"}', 'native/payload/runtime/d3d9.dll': b'MZ',
                 'native/root/rtx-remix/mods/m/mod.usda': b'#usda', 'addon.json': b'{}'}
        for rel, data in files.items():
            self.write(rel, data)
        self.assertEqual(pl.folder_layout(self.dir), (pl.NATIVE, None))
        moved = pl.to_vanilla(self.dir, 'pack')
        self.assertEqual(sorted(moved), sorted(pl.archive_name(rel, 'pack') for rel in files if rel.startswith('native/')))
        self.assertFalse((self.dir / 'native').exists())
        for rel, data in files.items():
            where = self.dir / (rel if rel == 'addon.json' else pl.archive_name(rel, 'pack'))
            self.assertEqual(where.read_bytes(), data, rel)
        self.assertEqual(pl.folder_layout(self.dir), (pl.VANILLA, 'pack'))

    def test_a_taken_name_is_refused(self):
        self.write('native/manifest.json')
        self.write(PREFIX + 'pack/manifest.json', b'other')
        with self.assertRaisesRegex(pl.LayoutError, 'in the way'):
            pl.to_vanilla(self.dir, 'pack')
        self.assertEqual((self.dir / PREFIX / 'pack' / 'manifest.json').read_bytes(), b'other')

    def test_a_folder_with_no_manifest_has_no_layout_and_one_with_two_is_refused(self):
        self.assertIsNone(pl.folder_layout(self.dir))
        self.write(PREFIX + 'a/manifest.json')
        self.assertEqual(pl.folder_layout(self.dir), (pl.VANILLA, 'a'))
        self.write(PREFIX + 'b/manifest.json')
        with self.assertRaisesRegex(pl.LayoutError, '2 package manifests'):
            pl.folder_layout(self.dir)
        (self.dir / PREFIX / 'b' / 'manifest.json').unlink()
        self.write('native/manifest.json')
        with self.assertRaisesRegex(pl.LayoutError, 'both package layouts'):
            pl.folder_layout(self.dir)


if __name__ == '__main__':
    unittest.main()
