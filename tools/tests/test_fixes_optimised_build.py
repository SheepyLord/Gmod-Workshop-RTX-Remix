"""ADR 0291: the RTX fixes' client module is built with optimisation. Checks the recipe (the pins, the property
sheet, the build script, the cache key) and that the module packages/fixes carries is such a build."""
import json
import lzma
import re
import struct
import sys
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path
from unittest import mock

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'tools' / 'ci'))
import cache_key  # noqa: E402

PINS = json.loads((REPO / 'tools/ci/pins.json').read_text(encoding='utf-8'))
CLIENT = PINS['fixes']['client_build']
SHEET = REPO / CLIENT['props']
MODULE = REPO / 'packages/fixes/modules/gmcl_RTXFixesBinary_win64.dll.xz'
MSBUILD = '{http://schemas.microsoft.com/developer/msbuild/2003}'
CODEVIEW, POGO = 2, 13


def debug_entries(image: bytes) -> list[tuple[int, bytes]]:
    """The PE debug directory of an x64 image as (type, data) pairs."""
    header = struct.unpack_from('<I', image, 0x3c)[0]
    if image[:2] != b'MZ' or image[header:header + 4] != b'PE\0\0':
        raise ValueError('not a PE image')
    sections = struct.unpack_from('<H', image, header + 6)[0]
    optional = header + 24
    if struct.unpack_from('<H', image, optional)[0] != 0x20b:
        raise ValueError('not a 64-bit image')
    table = optional + struct.unpack_from('<H', image, header + 20)[0]
    rva, size = struct.unpack_from('<II', image, optional + 112 + 6 * 8)
    start = None
    for index in range(sections):
        _, virtual, base, raw, offset = struct.unpack_from('<8sIIII', image, table + index * 40)
        if base <= rva < base + max(virtual, raw):
            start = offset + rva - base
    if start is None:
        return []
    found = []
    for index in range(size // 28):
        kind, length, _, pointer = struct.unpack_from('<IIII', image, start + index * 28 + 12)
        found.append((kind, image[pointer:pointer + length]))
    return found


class FixesOptimisedBuildTests(unittest.TestCase):
    def test_the_pins_name_the_optimised_configuration(self):
        self.assertEqual(CLIENT['configuration'], 'Release')
        self.assertTrue(SHEET.is_file(), SHEET)
        # The sheet ships with the module's GPL source: the builder copies this folder into the add-on.
        self.assertTrue(CLIENT['props'].startswith('packages/fixes/licenses/oversized-skinning/'), CLIENT['props'])

    def test_the_sheet_adds_symbols_and_leaves_code_generation_alone(self):
        root = ET.parse(SHEET).getroot()
        group, = root.findall(f'{MSBUILD}ItemDefinitionGroup')
        self.assertEqual(group.get('Condition'), "'$(Configuration)|$(Platform)' == 'Release|x64'")
        compile_, = group.findall(f'{MSBUILD}ClCompile')
        link, = group.findall(f'{MSBUILD}Link')
        settings = {child.tag.replace(MSBUILD, ''): (child.text or '') for child in list(compile_) + list(link)}
        self.assertEqual(settings['DebugInformationFormat'], 'ProgramDatabase')
        self.assertEqual(settings['GenerateDebugInformation'], 'DebugFull')
        self.assertEqual(settings['LinkTimeCodeGeneration'], 'UseLinkTimeCodeGeneration')
        # No build folder in the shipped file: the PDB is named by its file name only.
        self.assertIn('/PDBALTPATH:%_PDB%', settings['AdditionalOptions'])
        self.assertTrue(settings['AdditionalOptions'].startswith('%(AdditionalOptions)'))
        # Optimisation, the run-time library, exceptions and floating point stay the configuration's own.
        for name in ('Optimization', 'WholeProgramOptimization', 'InlineFunctionExpansion', 'RuntimeLibrary',
                     'ExceptionHandling', 'FloatingPointModel', 'PreprocessorDefinitions', 'OptimizeReferences',
                     'EnableCOMDATFolding'):
            self.assertNotIn(name, settings)

    def test_the_build_script_builds_the_client_module_that_way(self):
        script = (REPO / 'tools/ci/build_modules.ps1').read_text(encoding='utf-8')
        self.assertIn('$pins.fixes.client_build', script)
        self.assertIn('/p:Configuration=$($client.configuration)', script)
        self.assertIn('/p:ForceImportAfterCppTargets=$clientProps', script)
        self.assertNotIn('Configuration=ReleaseWithSymbols', script)
        # RTX Water and the debug module keep their plain Release builds.
        self.assertEqual(script.count('ForceImportAfterCppTargets'), 1)
        # The PDB is kept outside the folder a package is made from.
        self.assertIn("Join-Path $Work 'symbols'", script)

    def test_the_cache_key_covers_the_sheet(self):
        seen = []

        def record(paths, extra=None):
            seen.extend(paths)
            return 'key'

        with mock.patch.object(cache_key, 'digest', record):
            cache_key.modules()
        self.assertIn(SHEET, seen)

    def test_the_packaged_module_is_an_optimised_build(self):
        stored = MODULE.read_bytes()
        if stored.startswith(b'version https://git-lfs'):
            self.skipTest('the module is a Git LFS pointer in this checkout')
        entries = debug_entries(lzma.decompress(stored))
        codeview = [data for kind, data in entries if kind == CODEVIEW and data[:4] == b'RSDS']
        self.assertEqual(len(codeview), 1)
        name = codeview[0][24:].split(b'\0')[0].decode('utf-8')
        self.assertTrue(re.fullmatch(r'[\w.-]+\.pdb', name), f'the PDB is named with a path: {name!r}')
        # The linker marks an image made with link-time code generation ("LTCG", stored low byte first).
        marks = [data[:4] for kind, data in entries if kind == POGO]
        self.assertEqual(marks, [b'GCTL'], 'the packaged client module was not linked with link-time code generation')

    def test_the_debug_directory_reader_refuses_other_files(self):
        with self.assertRaises(ValueError):
            debug_entries(b'MZ' + bytes(0x40))
        with self.assertRaises(ValueError):
            debug_entries(b'not an image at all' + bytes(0x40))


if __name__ == '__main__':
    unittest.main()
