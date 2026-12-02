"""Exercise the read-only loader route audit with small PE files built under out/tmp."""
import contextlib
import io
import json
import struct
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'tools' / 'qa'))
import loader_route_audit as audit  # noqa: E402

DATA, PDATA, TEXT = 0x1000, 0x2000, 0x3000
IMAGE_END = 0x4000
BASE = 0x180000000
MARKERS = (b'launcher.dll', b'LauncherMain')
WINMM = {'wInMm.DLL': ('timeGetTime', 2)}  # #2 is ordinal-only
WSOCK = {'wSoCk32.dLl': ('WSAStartup', 116)}


def image(*, dll=False, x86=False, imports=None, delayed=None, markers=(), export=None, forward=None,
          jumps=(), entries=(), entry=TEXT, original_thunks=True):
    """Three sections at distinct RVAs/file offsets. The indirect jump's slot contains a preferred-base VA."""
    header = bytearray(0x400)
    header[:2] = b'MZ'
    struct.pack_into('<I', header, 0x3c, 0x80)
    header[0x80:0x84] = b'PE\0\0'
    opt = 0x98
    opt_size = 0xe0 if x86 else 0xf0
    flags = 0x0002 | (0x2000 if dll else 0)
    struct.pack_into('<HHIIIHH', header, 0x84, 0x14c if x86 else 0x8664, 3, 0, 0, 0, opt_size, flags)
    struct.pack_into('<H', header, opt, 0x10b if x86 else 0x20b)
    struct.pack_into('<I', header, opt + 16, entry)
    if x86:
        struct.pack_into('<I', header, opt + 28, 0x400000)
    else:
        struct.pack_into('<Q', header, opt + 24, BASE)
    struct.pack_into('<II', header, opt + 32, 0x1000, 0x200)
    struct.pack_into('<II', header, opt + 56, IMAGE_END, len(header))
    directories = opt + (96 if x86 else 112)
    struct.pack_into('<I', header, directories - 4, 16)
    data = bytearray()
    text = bytearray(b'\x90' * (IMAGE_END - TEXT))

    def store(blob, alignment=1):
        data.extend(bytes(-len(data) % alignment))
        at = DATA + len(data)
        data.extend(blob)
        return at

    def directory(number, at, size):
        struct.pack_into('<II', header, directories + 8 * number, at, size)

    pointer = '<I' if x86 else '<Q'
    width = struct.calcsize(pointer)
    for modules, delay in ((imports, False), (delayed, True)):
        if not modules:
            continue
        stride = 32 if delay else 20
        size = stride * (len(modules) + 1)
        descriptors = store(bytes(size), 4)
        directory(13 if delay else 1, descriptors, size)
        for index, (module, symbols) in enumerate(modules.items()):
            name = store(module.encode('ascii') + b'\0')
            thunks = bytearray()
            for symbol in symbols:
                if isinstance(symbol, int):
                    value = (1 << (width * 8 - 1)) | symbol
                else:
                    value = store(b'\0\0' + symbol.encode('ascii') + b'\0', 2)
                thunks.extend(struct.pack(pointer, value))
            thunks.extend(bytes(width))
            lookup = store(thunks, width)
            iat = store(thunks, width)
            offset = descriptors - DATA + index * stride
            if delay:
                struct.pack_into('<8I', data, offset, 1, name, 0, iat, lookup, 0, 0, 0)
            else:
                struct.pack_into('<5I', data, offset, lookup if original_thunks else 0, 0, 0, name, iat)
    for marker in markers:
        store(marker + b'\0')
    if export:
        label, address = export
        at = store(bytes(40), 4)
        name = store(b'launcher.dll\0')
        if forward:
            address = store(forward.encode('ascii') + b'\0')
        function = store(struct.pack('<I', address), 4)
        name_rva = store(label.encode('ascii') + b'\0')
        names = store(struct.pack('<I', name_rva), 4)
        ordinal = store(bytes(2), 2)
        struct.pack_into('<7I', data, at - DATA + 12, name, 1, 1, 1, function, names, ordinal)
        directory(0, at, DATA + len(data) - at)
    for kind, at, target in jumps:
        if kind == 'E9':
            struct.pack_into('<Bi', text, at - TEXT, 0xe9, target - (at + 5))
        else:
            slot = store(struct.pack('<Q', BASE + target), 8) if kind == 'FF25' else target
            struct.pack_into('<2si', text, at - TEXT, b'\xff\x25', slot - (at + 6))
    pdata = bytearray()
    if entries:
        unwind = store(b'\x01\0\0\0', 4)
        pdata = b''.join(struct.pack('<III', begin, end, unwind) for begin, end in entries)
        directory(3, PDATA, len(pdata))

    sections = [(b'.rdata', DATA, data, 0x40000040), (b'.pdata', PDATA, pdata, 0x40000040),
                (b'.text', TEXT, text, 0x60000020)]
    body = bytearray()
    for index, (name, rva, content, characteristics) in enumerate(sections):
        at = opt + opt_size + 40 * index
        raw_size = (len(content) + 0x1ff) & ~0x1ff
        struct.pack_into('<8sIIII', header, at, name, len(content), rva, raw_size, len(header) + len(body))
        struct.pack_into('<I', header, at + 36, characteristics)
        body.extend(content)
        body.extend(bytes(raw_size - len(content)))
    return bytes(header + body)


class LoaderRouteAuditTests(unittest.TestCase):
    def setUp(self):
        tmp = REPO / 'out' / 'tmp'
        tmp.mkdir(parents=True, exist_ok=True)
        scratch = tempfile.TemporaryDirectory(prefix='loader-routes-', dir=tmp)
        self.addCleanup(scratch.cleanup)
        self.game = Path(scratch.name)
        self.bin = self.game / 'bin' / 'win64'
        self.bin.mkdir(parents=True)

    def launcher(self, **changes):
        options = dict(dll=True, imports=WSOCK, export=('LauncherMain', TEXT), entries=[(TEXT, TEXT + 64)])
        options.update(changes)
        (self.bin / 'launcher.dll').write_bytes(image(**options))

    def caller(self):
        (self.game / 'gmod_win64.exe').write_bytes(image(imports=WINMM, markers=MARKERS))

    def run_audit(self):
        return audit.audit(self.game)

    def check(self, report, section, label):
        rows = report[section] if section == 'layout' else report[section]['checks']
        return next(row for row in rows if row['check'] == label)

    def test_x86_64_layout_prefers_entry(self):
        exe = self.bin / 'gmod.exe'
        exe.write_bytes(image(imports=WINMM, markers=MARKERS, original_thunks=False))
        self.launcher(imports={'WSOCK32.dll': (115, 116)})
        for name in ('client.dll', 'lua_shared.dll'):
            (self.bin / name).write_bytes(image(dll=True))
        report = self.run_audit()
        self.assertTrue(report['entry']['available'])
        self.assertTrue(report['launcher']['available'])
        self.assertEqual(report['selected_route'], 'entry')
        info = self.check(report, 'layout', 'bin/win64/gmod.exe')
        self.assertEqual((info['machine'], info['size']), (0x8664, exe.stat().st_size))
        self.assertFalse(self.check(report, 'layout', 'gmod_win64.exe')['ok'])
        self.assertEqual(self.check(report, 'layout', 'client.dll')['paths'], ['bin/win64/client.dll'])
        coverage = self.check(report, 'entry', 'bin/win64/gmod.exe WINMM.dll proxy exports')
        self.assertEqual(coverage['static_imports'], ['timeGetTime', 2])
        self.assertEqual(self.check(report, 'launcher', 'AMD64 launcher caller')['files'], ['bin/win64/gmod.exe'])

    def test_default_layout_and_renamed_callers(self):
        self.caller()
        self.launcher()
        (self.bin / 'renamed.exe').write_bytes(image(imports={'launcher.dll': ('LauncherMain',)}, markers=MARKERS))
        (self.game / 'only_one_marker.exe').write_bytes(image(markers=MARKERS[:1]))
        modules = self.game / 'garrysmod' / 'bin' / 'win64'
        modules.mkdir(parents=True)
        for name in ('client.dll', 'lua_shared.dll'):
            (modules / name).write_bytes(image(dll=True))
        report = self.run_audit()
        self.assertFalse(report['entry']['available'])
        self.assertEqual(report['selected_route'], 'launcher')
        caller = self.check(report, 'launcher', 'AMD64 launcher caller')
        self.assertCountEqual(caller['files'], ['gmod_win64.exe', 'bin/win64/renamed.exe'])
        local = self.check(report, 'launcher', 'bin/win64/renamed.exe early WSOCK32.dll dependencies')
        self.assertEqual(local['importing_wsock32'], [])
        for name in ('client.dll', 'lua_shared.dll'):
            self.assertEqual(self.check(report, 'layout', name)['paths'], [f'garrysmod/bin/win64/{name}'])

    def test_entry_checks_belong_to_one_executable(self):
        (self.bin / 'gmod.exe').write_bytes(image(imports=WINMM, entry=DATA))
        other = self.bin / 'gmod_win64.exe'
        other.write_bytes(image())
        self.assertFalse(self.run_audit()['entry']['available'])
        for remaining in (13, 14):
            with self.subTest(remaining=remaining):
                other.write_bytes(image(imports=WINMM, entry=IMAGE_END - remaining))
                report = self.run_audit()
                self.assertEqual(report['entry']['available'], remaining == 14)
                row = self.check(report, 'entry', 'bin/win64/gmod_win64.exe entry point')
                self.assertEqual(row['available_bytes'], remaining)

    def test_direct_and_indirect_jumps(self):
        self.caller()
        start, middle, target = TEXT + 0x80, TEXT + 0xc0, TEXT + 0x20
        for jumps, path in [([('E9', start, target)], [start, target]),
                            ([('FF25', start, target)], [start, target]),
                            ([('E9', start, middle), ('FF25', middle, target)], [start, middle, target])]:
            with self.subTest(jumps=jumps):
                self.launcher(export=('LauncherMain', start), jumps=jumps, entries=[(target - 5, target + 14)])
                report = self.run_audit()
                self.assertTrue(report['launcher']['available'])
                self.assertEqual(self.check(report, 'launcher', 'LauncherMain export')['export_rva'], start)
                row = self.check(report, 'launcher', 'LauncherMain exception-table coverage')
                self.assertEqual((row['jump_path'], row['target_rva'], row['available_bytes']), (path, target, 14))
                self.assertTrue(self.check(report, 'launcher', 'LauncherMain in the current proxy')['advisory'])

    def test_jump_chain_bounds(self):
        self.caller()
        chain = [('E9', TEXT + i * 16, TEXT + (i + 1) * 16) for i in range(9)]
        for count in (8, 9):
            with self.subTest(count=count):
                target = TEXT + 16 * count
                self.launcher(jumps=chain[:count], entries=[(target, target + 20)])
                report = self.run_audit()
                self.assertEqual(report['launcher']['available'], count == 8)
                if count == 8:
                    note = self.check(report, 'launcher', 'LauncherMain in the current proxy')
                    self.assertIn('8 jumps', note['evidence'])
        for jump, reason in [(('E9', TEXT, TEXT), 'revisits'), (('E9', TEXT, IMAGE_END), 'leaves the image'),
                             (('FF25', TEXT, IMAGE_END + 8), 'leaves the image'),
                             (('FF25-slot', TEXT, IMAGE_END - 4), 'readable bytes'),
                             (('E9', TEXT, DATA), 'outside executable sections')]:
            with self.subTest(jump=jump):
                self.launcher(jumps=[jump])
                report = self.run_audit()
                self.assertFalse(report['launcher']['available'])
                self.assertIn(reason, self.check(report, 'launcher', 'LauncherMain exception-table coverage')['evidence'])

    def test_short_or_missing_exception_entry(self):
        self.caller()
        target = TEXT + 32
        for entries, available in [([(target - 8, target + 13), (target + 13, target + 80)], 13),
                                   ([(TEXT, target)], 0), ([], 0)]:
            with self.subTest(entries=entries):
                self.launcher(export=('LauncherMain', target), entries=entries)
                report = self.run_audit()
                self.assertFalse(report['launcher']['available'])
                row = self.check(report, 'launcher', 'LauncherMain exception-table coverage')
                self.assertEqual(row['available_bytes'], available)

    def test_missing_or_forwarded_launcher_export(self):
        self.caller()
        for options, named in [({'export': None}, False), ({'export': ('launchermain', TEXT)}, False),
                               ({'forward': 'other.LauncherMain'}, True)]:
            with self.subTest(options=options):
                self.launcher(**options)
                report = self.run_audit()
                self.assertFalse(report['launcher']['available'])
                self.assertEqual(self.check(report, 'launcher', 'LauncherMain export')['ok'], named)
                if named:
                    self.assertIn('forwards to other.LauncherMain',
                                  self.check(report, 'launcher', 'LauncherMain exception-table coverage')['evidence'])

    def test_both_proxies_need_a_static_import(self):
        self.caller()
        (self.bin / 'gmod.exe').write_bytes(image(delayed=WINMM))
        self.launcher(imports={'WS2_32.dll': ('WSAStartup',)})
        report = self.run_audit()
        self.assertIsNone(report['selected_route'])
        self.assertFalse(self.check(report, 'entry', 'bin/win64/gmod.exe static WINMM.dll import')['ok'])
        self.assertFalse(self.check(report, 'launcher', 'bin/win64/launcher.dll static WSOCK32.dll import')['ok'])
        self.launcher(imports=None, delayed=WSOCK)
        report = self.run_audit()
        self.assertFalse(report['available'])
        row = self.check(report, 'launcher', 'bin/win64/launcher.dll static WSOCK32.dll import')
        self.assertIn('0 static', row['evidence'])
        self.assertIn('delay import at RVA', row['evidence'])

    def test_missing_proxy_names_and_ordinals(self):
        self.caller()
        (self.bin / 'gmod.exe').write_bytes(image(imports={'WINMM.dll': ('timeGetTime', 'timegettime', 1000)}))
        self.launcher(imports={'WSOCK32.dll': ('WSAStartup', 1000, 4000)}, delayed={'WSOCK32.dll': ('futureName',)})
        report = self.run_audit()
        self.assertFalse(report['available'])
        entry = self.check(report, 'entry', 'bin/win64/gmod.exe WINMM.dll proxy exports')
        launcher = self.check(report, 'launcher', 'bin/win64/launcher.dll WSOCK32.dll proxy exports')
        self.assertEqual(entry['missing'], ['timegettime', 1000])
        self.assertEqual(launcher['missing'], [4000, 'futureName'])
        self.assertEqual(launcher['delay_imports'], ['futureName'])
        self.launcher()
        self.assertEqual(self.run_audit()['selected_route'], 'launcher')

    def test_32_bit_executables_and_launcher(self):
        for exe in (self.game / 'gmod_win64.exe', self.bin / 'gmod.exe'):
            exe.write_bytes(image(x86=True, imports=WINMM, markers=MARKERS))
        self.launcher()
        report = self.run_audit()
        self.assertFalse(report['available'])
        self.assertEqual(self.check(report, 'layout', 'bin/win64/gmod.exe')['machine'], 0x14c)
        self.assertEqual(self.check(report, 'launcher', 'AMD64 launcher caller')['files'], [])
        self.caller()
        self.launcher(x86=True)
        report = self.run_audit()
        self.assertFalse(report['available'])
        self.assertFalse(self.check(report, 'launcher', 'bin/win64/launcher.dll AMD64 image')['ok'])

    def test_same_folder_import_is_only_a_warning(self):
        self.launcher()
        caller = image(markers=MARKERS, imports={'EARLY.dll': (1,), 'quiet.dll': (1,), 'binonly.dll': (1,)},
                       delayed={'later.dll': (1,)})
        (self.game / 'renamed.exe').write_bytes(caller)
        for dll in (self.game / 'early.dll', self.game / 'later.dll', self.bin / 'binonly.dll'):
            dll.write_bytes(image(dll=True, imports=WSOCK))
        (self.game / 'quiet.dll').write_bytes(image(dll=True, delayed=WSOCK))
        report = self.run_audit()
        row = self.check(report, 'launcher', 'renamed.exe early WSOCK32.dll dependencies')
        self.assertTrue(row['advisory'])
        self.assertFalse(row['ok'])
        self.assertCountEqual(row['local_imports'], ['early.dll', 'quiet.dll'])
        self.assertEqual(row['importing_wsock32'], ['early.dll'])
        self.assertEqual(report['selected_route'], 'launcher')
        with contextlib.redirect_stdout(io.StringIO()) as output:
            self.assertEqual(audit.main(['--game', str(self.game)]), 0)
        self.assertIn('warning renamed.exe', output.getvalue())

    def test_known_dlls_gate_each_route(self):
        (self.bin / 'gmod.exe').write_bytes(image(imports=WINMM, markers=MARKERS))
        self.launcher()
        winmm = ('WINMM', 'other.dll', 1)
        wsock = ('other', r'%SystemRoot%\System32\WsOcK32.DlL', 1)
        for values, entry, launcher in [([], True, True), ([winmm], False, True),
                                        ([wsock], True, False), ([winmm, wsock], False, False)]:
            with self.subTest(values=values):
                registry = mock.Mock(KEY_READ=1, KEY_WOW64_64KEY=256)
                registry.OpenKey.return_value = contextlib.nullcontext('key')
                registry.QueryInfoKey.return_value = (0, len(values), 0)
                registry.EnumValue.side_effect = lambda key, index: values[index]
                with mock.patch.dict(sys.modules, {'winreg': registry}):
                    report = audit.audit(self.game, windows=True)
                registry.OpenKey.assert_called_once_with(registry.HKEY_LOCAL_MACHINE, audit.KNOWN_DLLS, 0, 257)
                self.assertEqual((report['entry']['available'], report['launcher']['available']), (entry, launcher))
                self.assertTrue(report['known_dlls_checked'])
        registry.OpenKey.side_effect = PermissionError('registry read denied')
        with mock.patch.dict(sys.modules, {'winreg': registry}), contextlib.redirect_stdout(io.StringIO()) as output:
            self.assertEqual(audit.main(['--game', str(self.game), '--windows', '--json']), 2)
        self.assertIn('registry read denied', json.loads(output.getvalue())['error'])

    def test_cli_exit_codes_and_formats(self):
        def run(*args, status):
            result = subprocess.run([sys.executable, str(REPO / 'tools/qa/loader_route_audit.py'), *args],
                                    capture_output=True, text=True)
            self.assertEqual(result.returncode, status, (result.stdout, result.stderr))
            return result.stdout

        game = ['--game', str(self.game)]
        self.assertIn('overall: not available', run(*game, status=1))
        self.assertIsNone(json.loads(run(*game, '--json', status=1))['selected_route'])
        self.caller()
        self.launcher()
        self.assertIn('launcher route: available', run(*game, status=0))
        result = json.loads(run(*game, '--json', status=0))
        self.assertEqual(result, json.loads(json.dumps(self.run_audit())))
        self.assertIn('error', json.loads(run('--json', status=2)))
        self.assertIn('error', json.loads(run('--game', str(self.game / 'missing'), '--json', status=2)))
        broken = bytearray((self.bin / 'launcher.dll').read_bytes())
        struct.pack_into('<II', broken, 0x98 + 112 + 8, IMAGE_END + 1, 20)
        (self.bin / 'launcher.dll').write_bytes(broken)
        self.assertIn('directory 1', json.loads(run(*game, '--json', status=2))['error'])
        (self.bin / 'launcher.dll').write_bytes(b'MZ')
        self.assertIn('launcher.dll', json.loads(run(*game, '--json', status=2))['error'])


if __name__ == '__main__':
    unittest.main()
