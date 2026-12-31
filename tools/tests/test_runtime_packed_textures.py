"""Packed textures as the renderer reads them (runtime patch 0265, ADR 0750)."""
import re
import subprocess
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import packed_unit  # noqa: E402
import runtime_patch_text as patches  # noqa: E402
import test_pack_textures  # noqa: E402

READER = ('src/dxvk/rtx_render/rtx_packed_texture.h', 'src/dxvk/rtx_render/rtx_usdz_archive.h')
UNIT_TEST = 'tests/rtx/unit/test_packed_texture.cpp'
MANAGER = 'src/dxvk/rtx_render/rtx_asset_data_manager.cpp'
ATMOSPHERE = 'src/dxvk/rtx_render/rtx_atmosphere.cpp'


class ReaderTests(test_pack_textures.Case):
    def test_the_renderers_reader_and_the_packages_packer(self):
        """The fork's own test: ranges and damage on a made-up archive, then every texture of an archive that texpack wrote."""
        dds = test_pack_textures.dds
        folder = self.root / 'textures'
        files = {'a.dds': dds(2048, 1024, 12, seed=1), 'Sub/b c.dds': dds(64, 64, 7, seed=2), 'one.dds': dds(512, 512, 1, block=8, dxgi=71, seed=3)}
        for name, data in files.items():
            (folder / name).parent.mkdir(parents=True, exist_ok=True)
            (folder / name).write_bytes(data)
        listed = self.root / 'list.txt'
        listed.write_text(''.join(f'{name}\t{folder / name}\n' for name in files), encoding='utf-8')
        subprocess.run([str(self.texpack), 'pack', str(listed), str(self.root / 'textures-1.usdz')], check=True, capture_output=True)
        unit = packed_unit.build(self, 'test_packed_texture', UNIT_TEST, *READER)
        done = subprocess.run([str(unit), str(self.root / 'fixture'), str(self.root / 'textures-1.usdz'), str(folder)], capture_output=True, text=True, timeout=120)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertIn("packer's archive: 3 textures equal", done.stdout)
        self.assertIn('all checks passed', done.stdout)


class PatchTests(unittest.TestCase):
    def setUp(self):
        self.patch = patches.read(patches.one_patch(265))

    def test_the_sizes_are_the_packers(self):
        reader = patches.rebuilt('src/dxvk/rtx_render/rtx_usdz_archive.h')
        packer = (patches.REPO / 'tools' / 'texpack' / 'texpack.cpp').read_text(encoding='utf-8')
        for ours, theirs in ((r'kMaxFrame = std::size_t\{4\} << 20', r'kMaxFrameSize = 4u << 20'), (r'kInfoId = 0x4C4E', r'kPackedId = 0x4C4E'),
                             (r'kZstandard = 93', r'kZstandard = 93')):
            self.assertRegex(packer, ours)
            self.assertRegex(reader, theirs)

    def test_a_loose_file_comes_first(self):
        added = patches.added_lines(self.patch, MANAGER)
        own = added[added.index('AssetDataManager::findOwnTexture'):]
        self.assertLess(own.index('loose->load(path)'), own.index('textures-1.usdz'))

    def test_live_reload_sees_a_new_loose_file(self):
        """A packed texture is watched under the name that a loose file would have, whatever its capitals (review of PR 92)."""
        self.assertIn('m_info.yieldsToFile = !m_archive->source.file;', patches.added_lines(self.patch, MANAGER))
        textures = patches.added_lines(self.patch, 'src/dxvk/rtx_render/rtx_texture_manager.cpp')
        self.assertIn('if (!assetData->info().mounted || assetData->info().yieldsToFile) {', textures)
        self.assertIn('m_isGone = error == ERROR_FILE_NOT_FOUND || error == ERROR_PATH_NOT_FOUND;', textures)
        watch = patches.added_lines(self.patch, 'src/dxvk/rtx_render/rtx_file_watch.cpp')
        self.assertIn('info.yieldsToFile ? makeFuturePath(info.filename) : makeCanonicalPath(info.filename)', watch)
        self.assertEqual(watch.count('[makeFileKey(filepath)]') + watch.count('find(makeFileKey(absFilepath))'), 2)

    def test_the_low_tiers_names_give_the_large_images(self):
        low = (patches.REPO / 'packages' / 'runtime' / 'layers' / 'low.conf').read_text(encoding='utf-8')
        self.assertEqual(len(re.findall(r'^rtx\.atmosphere\.starMap\w*Texture = atmosphere/\w+_4096\.dds$', low, re.M)), 3)
        self.assertIn('findOwnTexture(large, 1)', patches.added_lines(self.patch, ATMOSPHERE))

    def test_add_ons_ask_the_export_by_its_name(self):
        name = 'NativeLoaderReadPackedDdsV1'
        self.assertIn(name, patches.added_lines(self.patch, MANAGER))
        for source in ('engine_guard/packed_reader.cpp', 'packages/advanced-material-editor/source/rtx_bridge/src/texture_ingest.cpp'):
            self.assertIn(f'"{name}"', (patches.REPO / source).read_text(encoding='utf-8'))


if __name__ == '__main__':
    unittest.main()
