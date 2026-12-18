"""Tests for windows_imports.py and the package's refusal of native files Windows 10 cannot load (ADR 0423)."""
import lzma
import shutil
import struct
import sys
import tempfile
import unittest
from pathlib import Path

TESTS = Path(__file__).resolve().parent
TOOLS = TESTS.parent
REPO = TOOLS.parent
sys.path.insert(0, str(TOOLS))
sys.path.insert(0, str(TESTS))
import package_workshop as pw  # noqa: E402
import windows_imports as wi  # noqa: E402
from test_package_workshop import ADDON, FIXES, RUNTIME, write_package  # noqa: E402

SCRATCH = REPO / 'out' / 'tmp'


def make_pe(static=None, delay=None, pe64=True) -> bytes:
    """A minimal PE image whose one section holds the given import tables ({dll: [function, ...]})."""
    static, delay = static or {}, delay or {}
    base, raw = 0x1000, 0x200
    width, form = (8, '<Q') if pe64 else (4, '<I')
    import_size, delay_size = 20 * (len(static) + 1), 32 * (len(delay) + 1)
    blob = bytearray(import_size + delay_size)

    def put(data: bytes) -> int:
        rva = base + len(blob)
        blob.extend(data)
        return rva

    def table(names) -> int:
        named = [put(b'\0\0' + n.encode() + b'\0') for n in names]
        while len(blob) % width:
            blob.append(0)
        return put(b''.join(struct.pack(form, r) for r in named) + bytes(width))

    rows = []
    for dll, names in static.items():
        lookup = table(names)
        rows.append(struct.pack('<IIIII', lookup, 0, 0, put(dll.encode() + b'\0'), lookup))
    blob[:20 * len(rows)] = b''.join(rows)
    rows = []
    for dll, names in delay.items():
        lookup = table(names)
        rows.append(struct.pack('<8I', 1, put(dll.encode() + b'\0'), 0, 0, lookup, 0, 0, 0))
    blob[import_size:import_size + 32 * len(rows)] = b''.join(rows)
    blob.extend(bytes(-len(blob) % 0x200))
    optional_size = 240 if pe64 else 224
    head = bytearray(raw)
    head[:2] = b'MZ'
    struct.pack_into('<I', head, 0x3C, 0x40)
    head[0x40:0x44] = b'PE\0\0'
    struct.pack_into('<HHIIIHH', head, 0x44, 0x8664 if pe64 else 0x14C, 1, 0, 0, 0, optional_size, 0x2022)
    optional = 0x58
    struct.pack_into('<H', head, optional, 0x20B if pe64 else 0x10B)
    directories = optional + (112 if pe64 else 96)
    struct.pack_into('<I', head, directories - 4, 16)
    struct.pack_into('<II', head, directories + 8, base, import_size)
    if delay:
        struct.pack_into('<II', head, directories + 8 * 13, base + import_size, delay_size)
    section = optional + optional_size
    head[section:section + 8] = b'.idata\0\0'
    struct.pack_into('<IIII', head, section + 8, len(blob), base, len(blob), raw)
    return bytes(head) + bytes(blob)


class ReaderTests(unittest.TestCase):
    def test_a_static_import_of_a_windows_11_function_is_found(self):
        image = make_pe(static={'KERNEL32.dll': ['CreateFileW', 'CreateIoRing'], 'ole32.dll': ['CoInitializeEx']})
        self.assertIn(('kernel32.dll', 'CreateFileW', 'static'), wi.imports(image))
        self.assertEqual(wi.windows11_only(wi.imports(image)), [('kernel32.dll', 'CreateIoRing', 'static')])

    def test_a_delay_load_is_reported_as_such(self):
        image = make_pe(static={'kernel32.dll': ['CreateFileW']}, delay={'kernel32.dll': ['SubmitIoRing']})
        self.assertEqual(wi.windows11_only(wi.imports(image)), [('kernel32.dll', 'SubmitIoRing', 'delay')])

    def test_windows_10_functions_and_other_dlls_pass(self):
        image = make_pe(static={'kernel32.dll': ['CreateFileW', 'PssCaptureSnapshot'], 'rtxio.dll': ['rtxioCreate'],
                                'thirdparty.dll': ['CreateIoRing']})
        self.assertEqual(wi.windows11_only(wi.imports(image)), [])

    def test_the_api_set_and_32_bit_images(self):
        image = make_pe(static={'api-ms-win-core-ioring-l1-1-0.dll': ['AnyFunction']}, pe64=False)
        self.assertEqual(wi.windows11_only(wi.imports(image)),
                         [('api-ms-win-core-ioring-l1-1-0.dll', 'AnyFunction', 'static')])

    def test_what_is_not_a_pe_image_is_skipped(self):
        with tempfile.TemporaryDirectory(dir=SCRATCH) as folder:
            for name, data in (('fake.dll', b'MZ runtime'), ('text.dll', b'hello'), ('empty.dll', b''),
                               ('cut.dll', make_pe(static={'kernel32.dll': ['CreateIoRing']})[:0x150])):
                (Path(folder) / name).write_bytes(data)
                self.assertIsNone(wi.check_file(Path(folder) / name), name)

    def test_the_command_line(self):
        with tempfile.TemporaryDirectory(dir=SCRATCH) as folder:
            top = Path(folder)
            (top / 'ok.dll').write_bytes(make_pe(static={'kernel32.dll': ['CreateFileW']}))
            (top / 'notes.txt').write_bytes(make_pe(static={'kernel32.dll': ['CreateIoRing']}))
            self.assertEqual(wi.main([str(top)]), 0)
            (top / 'sub').mkdir()
            (top / 'sub' / 'late.exe').write_bytes(make_pe(delay={'kernel32.dll': ['CreateIoRing']}))
            self.assertEqual(wi.main([str(top)]), 0, 'a delay-load alone is reported, not refused')
            (top / 'sub' / 'rtxio.dll').write_bytes(make_pe(static={'kernel32.dll': ['CreateIoRing']}))
            self.assertEqual(wi.main([str(top), '--json']), 1)
            self.assertEqual(set(wi.scan([top])), {str(top / 'sub' / 'late.exe'), str(top / 'sub' / 'rtxio.dll')})
            self.assertEqual(wi.main([str(top / 'missing')]), 2)


class PackageTests(unittest.TestCase):
    def setUp(self):
        SCRATCH.mkdir(parents=True, exist_ok=True)
        self.root = Path(tempfile.mkdtemp(prefix='test-windows-imports-', dir=SCRATCH))
        self.fixes = write_package(self.root / 'fixes', *FIXES)

    def tearDown(self):
        shutil.rmtree(self.root, ignore_errors=True)

    def combine(self, rtxio: bytes) -> dict:
        manifest, files = RUNTIME
        runtime = write_package(self.root / 'runtime', manifest, {**files, 'native/payload/runtime/rtxio.dll': rtxio})
        return pw.combine([runtime, self.fixes], 'combined', '3.0.0', 'Combined', ADDON, self.root / 'out',
                          self.root / 'out.gma', force=True, validate=False)

    def test_a_static_windows_11_import_stops_the_package(self):
        with self.assertRaises(pw.CombineError) as caught:
            self.combine(make_pe(static={'kernel32.dll': ['CreateIoRing', 'SubmitIoRing']}))
        self.assertIn('Windows 10 cannot load native/payload/runtime/rtxio.dll', str(caught.exception))
        self.assertIn('kernel32.dll!CreateIoRing', str(caught.exception))
        self.assertFalse((self.root / 'out.gma').exists())

    def test_a_delay_load_is_a_warning_and_a_clean_file_none(self):
        summary = self.combine(make_pe(delay={'kernel32.dll': ['CreateIoRing']}))
        self.assertEqual(summary['warnings'], ['a Windows 11-only function, delay-loaded: native/payload/runtime/rtxio.dll: '
                                               'kernel32.dll!CreateIoRing (delay-load)'])
        summary = self.combine(make_pe(static={'kernel32.dll': ['CreateFileW']}))
        self.assertNotIn('warnings', summary)


class ShippedRuntimeTests(unittest.TestCase):
    def test_the_runtime_parts_rtxio_dll_loads_on_windows_10(self):
        """RTX IO 0.6.39557084's rtxio.dll needed Windows 11 (ADR 0423); the runtime part ships RTX IO 7's."""
        stored = REPO / 'packages' / 'runtime' / 'files' / 'rtxio.dll.xz'
        data = stored.read_bytes()
        if data.startswith(b'version https://git-lfs'):
            self.skipTest('Git LFS content not fetched')
        self.assertEqual(wi.windows11_only(wi.imports(lzma.decompress(data))), [])


if __name__ == '__main__':
    unittest.main()
