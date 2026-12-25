"""Replay the runtime's Workshop enhancement mount and check the loader boundary (patch 0205, issue 53)."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import runtime_patch_text as patches
from runtime_patch_unit import run_unit

RENDER = 'src/dxvk/rtx_render/'
MOUNT = RENDER + 'rtx_enhancement_mount.h'
EXPORTS = RENDER + 'rtx_enhancement_exports.h'
USDZ = RENDER + 'rtx_usdz_archive.h'
MACROS = 'src/util/util_export_macros.h'
UNIT = 'tests/rtx/unit/test_enhancement_mount.cpp'
EXPORT = 'NativeLoaderMountEnhancementsV1'


def layout(source):
    """Compare field types, names and order across the two independent Win64 builds."""
    code = ' '.join(line.partition('//')[0] for line in source.splitlines()).replace('std::', '')
    compact = ''.join(code.split())
    body = compact.partition('structNativeLoaderEnhancementV1{')[2].partition('};')[0]
    return [field for field in body.split(';') if field]


class EnhancementMountTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.patch = patches.read(patches.one_patch(205))
        cls.reader = patches.rebuilt(MOUNT)
        cls.manager = patches.added_lines(cls.patch, RENDER + 'rtx_asset_data_manager.cpp')

    def test_mapped_ranges_and_nested_archives(self):
        """Exercise the real C++ mount after the source file has been renamed."""
        output = run_unit(UNIT, MOUNT, EXPORTS, USDZ, MACROS)
        self.assertIn('checks passed', output)

    def test_loader_and_runtime_agree_on_the_entry_and_export(self):
        """An offset and a size are both uint64_t. Their order matters even when the stride fits."""
        proxy = patches.read(patches.REPO / 'loader/proxy/runtime.cpp')
        fields = ['const char* path', 'void* file', 'uint64_t offset', 'uint64_t size', 'uint64_t mtime']
        self.assertEqual(layout(proxy), [''.join(f.split()) for f in fields])
        self.assertEqual(layout(self.reader), layout(proxy))
        self.assertIn(f'"{EXPORT}"', proxy)
        self.assertIn('.archive.native_handle()', proxy)
        self.assertIn(f'REMIXAPI_CALL {EXPORT}(', patches.rebuilt(EXPORTS))

        self.assertIn(EXPORT, patches.added_lines(self.patch, 'src/d3d9/d3d9.def').split())
        self.assertIn(f'LOAD_SHIM_EXPORT({EXPORT})', patches.added_lines(self.patch, 'src/d3d9/d3d9_rtx_shim.cpp'))
        self.assertIn(f'REMIXAPI_CALL {EXPORT}(', self.manager)
        self.assertIn('.mountEnhancements(', self.manager)
        self.assertIn('test_enhancement_mount.cpp', patches.added_lines(self.patch, 'tests/rtx/unit/meson.build'))

    def test_the_runtime_uses_the_validated_file_for_both_texture_routes(self):
        """Both direct DDS and nested USDZ reads must use the pinned section."""
        self.assertIn('PAGE_READONLY', self.reader)
        self.assertIn('FILE_MAP_READ', self.reader)
        self.assertIn('.openMemory(', self.reader)
        self.assertIn('.subrange(', self.manager)
        self.assertIn('parseMemory(', self.manager)
        self.assertIn('->loadMounted(', self.manager)
        self.assertIn('.mounted', patches.added_lines(self.patch, RENDER + 'rtx_texture_manager.cpp'))


if __name__ == '__main__':
    unittest.main()
