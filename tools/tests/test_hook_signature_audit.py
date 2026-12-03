"""tools/qa/hook_signature_audit.py: reading signatures from C++ sources, and placing their matches against a PE
image's exception table. The image is built here: no game file is read."""
import contextlib
import io
import json
import struct
import sys
import tempfile
import unittest
from unittest import mock
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'tools' / 'qa'))
import hook_signature_audit as audit  # noqa: E402

ENTRY = bytes.fromhex('48895C2418' '4889542410' '48894C2408' '5556') + bytes(0x40 - 17)
LEAF = bytes.fromhex('0FB6815403000000C3')
TEXT = ENTRY + b'\xCC' * 0x10 + LEAF + b'\xCC' * 7
NEW = '48 89 5C 24 ? 48 89 54 24 ? 48 89 4C 24 ? 55 56'
OLD = '48 89 54 24 ? 48 89 4C 24 ? 55 56'

SOURCE = r'''
void Setup() {
    auto studiorenderdll = GetModuleHandleA("studiorender.dll");
    HMODULE fsModule = GetModuleHandle("filesystem_stdio.dll");
    if (!fsModule) fsModule = GetModuleHandle("filesystem.dll");
#ifdef _WIN64
    static const char Good_sign[] = "48 89 5C 24 ? 48 89 54 24 ? 48 89 4C 24 ? 55 56";
    static const char Bad_sign[] = "48 89 54 24 ? 48 89 4C 24 ? 55 56"; // "55 8B EC" was the 32-bit one
    static const char Split_sign[] =
        "0F B6 81 "
        "54";
    static const char Absent_sign[] = "DE AD BE EF 01 02";
#else
    static const char Good_sign[] = "55 8B EC 83 EC 18 8B C1";
#endif
    auto good = ScanSign(studiorenderdll, Good_sign, sizeof(Good_sign) - 1);
    auto bad = ScanSign(studiorenderdll, Bad_sign, sizeof(Bad_sign) - 1);
    void* leaf = reinterpret_cast<void*>(ScanSign(
        studiorenderdll,
        Split_sign,
        sizeof(Split_sign) - 1));
    auto absent = ScanSign(fsModule, Absent_sign, sizeof(Absent_sign) - 1);
    // auto gone = ScanSign(studiorenderdll, Gone_sign, 1); Setup_Hook(Gone, gone)
    /* Setup_Hook(Never, never)
       static const char Never_sign[] = "48 89 5C 24 18"; */
    Setup_Hook(Good, good)
    Setup_Hook(Bad, bad)
    Setup_Hook(Leaf, leaf)
    Setup_Hook(Absent, absent)
    static const char Text[] = "not a signature at all";
    const uint8_t* patch = engine ? static_cast<uint8_t*>(ScanSign(studiorenderdll, Bad_sign, 3)) : nullptr;
}
'''


HEADER = r'''
namespace HookEntry {
inline constexpr char FullX64[] = "48 89 5C 24 ? 48 89 54 24 ? 48 89 4C 24 ? 55 56";
inline constexpr char EarlierX64[] = "48 89 54 24 ? 48 89 4C 24 ? 55 56";
}
'''

CHECKED = r'''
void SetupChecked() {
    auto studiorenderdll = GetModuleHandleA("studiorender.dll");
    constexpr auto& Lighting_sign = HookEntry::FullX64;
    auto lighting = ScanFunctionEntry(studiorenderdll,
        Lighting_sign, "lighting");
    if (!lighting)
        lighting = ScanFunctionEntry(studiorenderdll,
            HookEntry::EarlierX64, "lighting", HookEntry::Unwind::Required);
    Setup_Hook(Lighting, lighting)
}
'''


def image(text: bytes, functions: list[tuple[int, int]]) -> bytes:
    """A minimal PE32+ file: .text at RVA 0x1000, .pdata at 0x2000 listing the functions' begin and end RVAs."""
    pdata = b''.join(struct.pack('<III', begin, end, 0) for begin, end in functions)
    header = bytearray(0x400)
    header[:2] = b'MZ'
    struct.pack_into('<I', header, 0x3c, 0x80)
    header[0x80:0x84] = b'PE\0\0'
    struct.pack_into('<HHIIIHH', header, 0x84, 0x8664, 2, 0, 0, 0, 0xF0, 0x2022)
    optional = 0x98
    struct.pack_into('<H', header, optional, 0x20b)
    struct.pack_into('<Q', header, optional + 24, 0x180000000)
    struct.pack_into('<II', header, optional + 112 + 3 * 8, 0x2000, len(pdata))
    table = optional + 0xF0
    struct.pack_into('<8sIIII', header, table, b'.text', len(text), 0x1000, len(text), 0x400)
    struct.pack_into('<I', header, table + 36, 0x60000020)
    struct.pack_into('<8sIIII', header, table + 40, b'.pdata', len(pdata), 0x2000, len(pdata), 0x400 + len(text))
    struct.pack_into('<I', header, table + 76, 0x40000040)
    return bytes(header) + text + pdata


def with_rtti(pe: bytes, primary: list[int]) -> bytes:
    """Add an invented class with primary and secondary vtables in a read-only PE section."""
    data = bytearray(pe)
    rdata = bytearray(0x400)
    base = 0x180000000
    rdata[16:16 + len(b'.?AVFixture@@\0')] = b'.?AVFixture@@\0'
    for locator, meta, subobject in [(0x40, 0x90, 0), (0x180, 0x1c0, 8)]:
        struct.pack_into('<6I', rdata, locator, 1, subobject, 0, 0x3000, 0, 0x3000 + locator)
        struct.pack_into('<Q', rdata, meta, base + 0x3000 + locator)
        for slot, target in enumerate(primary):
            struct.pack_into('<Q', rdata, meta + 8 * (slot + 1), base + target)
    struct.pack_into('<H', data, 0x86, 3)
    table = 0x98 + 0xf0 + 2 * 40
    struct.pack_into('<8sIIII', data, table, b'.rdata', len(rdata), 0x3000, len(rdata), len(data))
    struct.pack_into('<I', data, table + 36, 0x40000040)
    return bytes(data + rdata)


class HookSignatureAuditTests(unittest.TestCase):
    def setUp(self):
        configured = Path(tempfile.gettempdir())
        root = configured if configured.is_relative_to(REPO / 'out') else REPO / 'out' / 'tmp'
        root.mkdir(parents=True, exist_ok=True)
        self.scratch = tempfile.TemporaryDirectory(prefix='hook-audit-', dir=root)
        self.addCleanup(self.scratch.cleanup)
        root = Path(self.scratch.name)
        self.source = root / 'source'
        self.source.mkdir()
        (self.source / 'hooks.cpp').write_text(SOURCE, encoding='utf-8')
        self.game = root / 'game'
        (self.game / 'bin' / 'win64').mkdir(parents=True)
        self.dll = self.game / 'bin' / 'win64' / 'studiorender.dll'
        self.dll.write_bytes(image(TEXT, [(0x1000, 0x1040)]))

    def test_water_requires_the_actual_getter_and_executable_queue_evidence(self):
        header = REPO / "packages/fixes/licenses/oversized-skinning/rtxwater/engine-lines/source/rtx_water/water_queue.h"
        for line, slot in (("X", 102), ("classic", 98)):
            getter, queued, immediate, append, runner = audit.water_signatures(header, line)
            self.assertEqual((getter["slot"], queued["slot"], immediate["slot"]), (slot, 145, 145))
            image = mock.Mock(spec=audit.Image)
            image.slot_targets.return_value = [512]
            image.section_bytes.return_value = b"changed"
            result = {}
            audit.line_result(getter, image, result)
            self.assertIn("error", result)
            image.slot_targets.assert_called_once_with(".?AVCMaterialSystem@@", slot)
            for row in (append, runner):
                # An image-wide match elsewhere must never authorize this context.
                image.matches.return_value = [100, 240]
                result = {}
                audit.line_result(row, image, result)
                self.assertEqual(result["matches"], 0)
                self.assertIn("error", result)
                image.matches.assert_not_called()

    def test_an_image_places_a_match(self):
        loaded = audit.Image(self.dll)
        self.assertEqual(loaded.matches(NEW), [0x1000])
        self.assertEqual(loaded.matches(OLD), [0x1005])
        self.assertEqual(loaded.place(0x1000), ('entry', None))
        self.assertEqual(loaded.place(0x1005), ('inside', 5))
        self.assertEqual(loaded.place(0x103f), ('inside', 0x3f))
        # The function's end address is not inside it, and a leaf has no entry in the table.
        self.assertEqual(loaded.place(0x1040), ('unlisted', None))
        self.assertEqual(loaded.matches('0F B6 81 54'), [0x1050])
        self.assertEqual(loaded.place(0x1050), ('unlisted', None))
        self.assertEqual(loaded.matches('DE AD BE EF'), [])

    def test_only_a_64_bit_image_is_read(self):
        other = Path(self.scratch.name) / 'other.dll'
        other.write_bytes(b'MZ' + bytes(0x200))
        with self.assertRaises(ValueError):
            audit.Image(other)
        broken = bytearray(image(TEXT, []))
        struct.pack_into('<H', broken, 0x98, 0x10b)
        other.write_bytes(bytes(broken))
        with self.assertRaises(ValueError):
            audit.Image(other)

    def test_an_image_without_an_exception_table_lists_nothing(self):
        self.dll.write_bytes(image(TEXT, []))
        self.assertEqual(audit.Image(self.dll).place(0x1005), ('unlisted', None))

    def test_the_sources_x64_signatures_and_their_uses(self):
        found = {entry['name']: entry for entry in audit.source_signatures(self.source)}
        self.assertEqual(sorted(found), ['Absent_sign', 'Bad_sign', 'Good_sign', 'Split_sign'])
        self.assertEqual(found['Good_sign']['signature'], NEW)  # not the 32-bit branch's
        self.assertEqual(found['Split_sign']['signature'], '0F B6 81 54')  # adjacent literals joined
        self.assertEqual(found['Good_sign']['modules'], ['studiorender.dll'])
        self.assertEqual(found['Absent_sign']['modules'], ['filesystem_stdio.dll', 'filesystem.dll'])
        hooks = {}
        for entry in audit.source_signatures(self.source):
            hooks.setdefault(entry['name'], []).append(entry['hook'])
        # Bad_sign is used twice: once for a detour, once in a scan whose result takes none.
        self.assertEqual({name: sorted(uses) for name, uses in hooks.items()},
                         {'Good_sign': [True], 'Bad_sign': [False, True], 'Split_sign': [True], 'Absent_sign': [True]})

    def test_comments_and_other_builds_are_left_out(self):
        text = audit.x64_text('a // b "c"\n/* d\n e */ f\n#ifndef _WIN64\ng\n#else\nh\n#endif\n#if X\ni\n#else\nj\n#endif\n"k // l"')
        self.assertEqual(text.split('\n'), ['a ', '', ' f', '', '', '', 'h', '', '', 'i', '', 'j', '', '"k // l"'])

    def test_the_audit_names_the_detour_inside_a_function(self):
        rows = audit.audit(self.source, self.game / 'bin' / 'win64')
        problems, notes = audit.findings(rows)
        self.assertEqual(len(problems), 1, problems)
        self.assertIn('Bad_sign', problems[0])
        self.assertIn('5 bytes inside a function', problems[0])
        # The module the sources name first is not in this game, nor is its fallback.
        self.assertEqual(len(notes), 1, notes)
        self.assertIn('Absent_sign', notes[0])
        self.assertIn('no such module', notes[0])
        by_name = {(row['name'], row['hook']): row['results'][0] for row in rows}
        self.assertEqual(by_name[('Good_sign', True)]['place'], 'entry')
        self.assertEqual(by_name[('Split_sign', True)]['place'], 'unlisted')

    def test_a_scan_the_module_checks_itself_is_never_a_problem(self):
        """The fixes' nineteenth patch: ScanFunctionEntry refuses a match inside a function, so its fallback
        signature, which matches five bytes in, is a note. Arrays come from a header, one through another name."""
        (self.source / 'hook_entry.h').write_text(HEADER, encoding='utf-8')
        (self.source / 'hooks.cpp').unlink()
        (self.source / 'checked.cpp').write_text(CHECKED, encoding='utf-8')
        entries = audit.source_signatures(self.source)
        self.assertEqual({(e['name'], e['signature'], e['hook'], e['checked']) for e in entries},
                         {('Lighting_sign', NEW, True, True), ('EarlierX64', OLD, True, True)})
        rows = audit.audit(self.source, self.game / 'bin' / 'win64')
        places = {row['name']: row['results'][0]['place'] for row in rows}
        self.assertEqual(places, {'Lighting_sign': 'entry', 'EarlierX64': 'inside'})
        problems, notes = audit.findings(rows)
        self.assertEqual(problems, [])
        self.assertEqual(len(notes), 1, notes)
        self.assertIn('EarlierX64', notes[0])
        self.assertIn('the module refuses such a match', notes[0])
        code, out, _ = self.run_main('--source', self.source, '--game', self.game)
        self.assertEqual(code, 0, out)
        self.assertIn('detour* Lighting_sign', out)
        # The same scans through the unchecked function are a problem again.
        (self.source / 'checked.cpp').write_text(CHECKED.replace('ScanFunctionEntry', 'ScanSign'), encoding='utf-8')
        problems, _ = audit.findings(audit.audit(self.source, self.game / 'bin' / 'win64'))
        self.assertEqual(len(problems), 1, problems)
        self.assertIn('EarlierX64', problems[0])

    def test_a_detour_whose_signature_matches_nothing_is_a_note(self):
        (self.game / 'bin' / 'win64' / 'filesystem_stdio.dll').write_bytes(image(TEXT, [(0x1000, 0x1040)]))
        problems, notes = audit.findings(audit.audit(self.source, self.game / 'bin' / 'win64'))
        self.assertEqual(len(problems), 1)
        self.assertEqual(len(notes), 1)
        self.assertIn('no match', notes[0])
        self.assertIn('filesystem_stdio.dll', notes[0])

    def run_main(self, *arguments):
        out, err = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            code = audit.main([str(a) for a in arguments])
        return code, out.getvalue(), err.getvalue()

    def test_exit_codes(self):
        code, out, _ = self.run_main('--source', self.source, '--game', self.game)
        self.assertEqual(code, 1)
        self.assertIn('PROBLEM Bad_sign', out)
        self.assertIn('INSIDE a function, 5 bytes after its entry', out)
        code, out, _ = self.run_main('--source', self.source, '--game', self.game, '--json')
        self.assertEqual(code, 1)
        self.assertIn('"problems"', out)
        (self.source / 'hooks.cpp').write_text(SOURCE.replace('Setup_Hook(Bad, bad)', ''), encoding='utf-8')
        code, out, _ = self.run_main('--source', self.source, '--game', self.game)
        self.assertEqual(code, 0, out)
        code, _, err = self.run_main('--source', self.source / 'missing', '--game', self.game)
        self.assertEqual(code, 2)
        self.assertIn('--source must be a folder', err)

    def test_selected_table_and_module_are_audited_for_each_line(self):
        (self.source / 'engine_line.h').touch()
        (self.source / 'fixture.h').write_text('inline constexpr char MeshX[] = "A1 B2 C3";\n'
                                              'inline constexpr char MeshClassic[] = "D4 E5 F6";', encoding='utf-8')
        (self.source / 'hooks.cpp').write_text('auto mod = GetModuleHandleA("fixture.dll");\n'
                                              'constexpr auto Mesh = EngineLine::Select(F::MeshX, F::MeshClassic);\n'
                                              'auto addr = ScanFunctionEntry(mod, Mesh, "mesh"); Setup_Hook(Mesh, addr);',
                                              encoding='utf-8')
        other = self.game / 'garrysmod' / 'bin' / 'win64'
        other.mkdir(parents=True)
        (other / 'fixture.dll').write_bytes(image(bytes.fromhex('A1 B2 C3 00 D4 E5 F6 C3'),
                                                 [(0x1000, 0x1004), (0x1004, 0x1008)]))
        version = self.dll.parent / 'vstdlib.dll'
        arguments = ['--source', self.source, '--game', self.game, '--json']
        for line, name, rva in [('X', b'VEngineCvar007\0', 0x1000), ('classic', b'VEngineCvar004\0', 0x1004)]:
            version.write_bytes(name)
            code, out, err = self.run_main(*arguments)
            self.assertEqual(code, 0, err or out)
            payload = json.loads(out)
            row, = payload['signatures']
            self.assertEqual((payload['line'], row['name'], row['hook'], row['results'][0]['rva']), (line, 'Mesh', True, rva))
        code, _, err = self.run_main(*arguments, '--line', 'X')
        self.assertEqual(code, 2)
        self.assertIn('game cvar interface identifies classic', err)
        version.write_bytes(b'VEngineCvar007\0VEngineCvar004\0')
        self.assertEqual(self.run_main(*arguments)[0], 2)

    def test_inactive_branches_and_unreached_fallback(self):
        guards = 'if constexpr (!EngineLine::IsClassic) { a("{"); } else { if (b) { classic(); } }'
        self.assertNotIn('a("{")', audit.select_blocks(guards, 'classic'))
        self.assertNotIn('classic()', audit.select_blocks(guards, 'X'))
        (self.source / 'hooks.cpp').write_text(CHECKED, encoding='utf-8')
        (self.source / 'fixture.h').write_text(HEADER, encoding='utf-8')
        rows = audit.audit(self.source, self.dll.parent, 'X')
        self.assertEqual(audit.findings(rows)[0], [])
        fallback, = [row for row in rows if row.get('fallback_for')]
        self.assertEqual(fallback['inactive'], 'Lighting_sign already resolved')

    def test_working_detour_fallback_and_exhausted_candidates(self):
        (self.source / 'hooks.cpp').write_text(CHECKED, encoding='utf-8')
        (self.source / 'fixture.h').write_text('inline constexpr char FullX64[] = "A1 A2 A3";\n'
                                              'inline constexpr char EarlierX64[] = "B1 B2 B3";', encoding='utf-8')
        (self.dll.parent / 'vstdlib.dll').write_bytes(b'VEngineCvar007\0')
        args = ('--source', self.source, '--game', self.game, '--line', 'X')
        self.dll.write_bytes(image(bytes.fromhex('B1 B2 B3 C3'), [(0x1000, 0x1004)]))
        code, out, err = self.run_main(*args)
        self.assertEqual(code, 0, err or out)
        self.assertIn('detour hooks.cpp / EarlierX64', out)
        self.assertIn('using EarlierX64', out)
        self.assertIn('1 live sites, 1 detours', out)

        self.dll.write_bytes(image(bytes.fromhex('90 B1 B2 B3 C3'), [(0x1000, 0x1005)]))
        code, out, err = self.run_main(*args, '--json')
        self.assertEqual(code, 1, err or out)
        payload = json.loads(out)
        problem, = payload['problems']
        self.assertIn('Lighting_sign (expected 1 match, found 0)', problem)
        self.assertIn('EarlierX64 (match has no verified function entry (inside))', problem)
        active, = [row for row in payload['signatures'] if 'inactive' not in row]
        self.assertTrue(active['hook'])

    def test_duplicate_overlapping_matches_and_unlisted_detour_fail(self):
        self.dll.write_bytes(image(bytes.fromhex('90 90 90 90 CC 90 C3 FF'), [(0x1000, 0x1004)]))
        loaded = audit.Image(self.dll)
        self.assertEqual(loaded.matches('90 90 90'), [0x1000, 0x1001])
        for signature, reason in [('90 90 90', 'found 2'), ('CC 90 C3', 'unlisted')]:
            result = {}
            audit.line_result(dict(signature=signature, scanner='ScanFunctionEntry', hook=True, checked=True), loaded, result)
            self.assertIn(reason, result['error'])

    def test_a_chained_unwind_fragment_is_not_a_detour_entry(self):
        pe = bytearray(with_rtti(image(bytes.fromhex('AA BB CC DD EE FF'),
                                       [(0x1000, 0x1003), (0x1003, 0x1006)]), [0x1000]))
        struct.pack_into('<I', pe, 0x400 + 6 + 12 + 8, 0x3300)
        pe[-0x100] = 0x21  # version 1, UNW_FLAG_CHAININFO
        self.dll.write_bytes(pe)
        result = {}
        audit.line_result(dict(signature='DD EE FF', scanner='ScanFunctionEntry', hook=True, checked=True),
                          audit.Image(self.dll), result)
        self.assertIn('chained unwind fragment', result['error'])

    def test_culling_fallback_expected_bytes_and_incomplete_group(self):
        (self.source / 'hooks.cpp').unlink()
        (self.source / 'culling_sites.h').write_text(r'''
            inline constexpr char TagX[] = "AA BB CC";
            inline constexpr char TagClassic[] = "AB BC CD";
            inline constexpr char Tail[] = "DE AD BE";
            inline constexpr Locator X[] = {
                {"group","fixture.dll","body","old",Tail,0,0,{0x21},{0x20}},
                {"group","fixture.dll","body","alternate",TagX,3,1,{0x21},{0x20}},
                {"group","fixture.dll","tail","tail",Tail,3,0,{0x31},{0x30}},
            };
            inline constexpr Locator Classic[] = {
                {"group","fixture.dll","body","new",TagClassic,3,0,{0x21},{0x20}},
            };
            inline constexpr Locator Shared[] = {};
        ''', encoding='utf-8')
        path = self.dll.parent / 'fixture.dll'
        path.write_bytes(image(bytes.fromhex('AA BB CC 99 21 DE AD BE 31 AB BC CD 21'), []))
        rows = audit.audit(self.source, self.dll.parent, 'X')
        self.assertEqual(audit.findings(rows)[0], [])
        self.assertTrue(all(r['group_resolved'] for r in rows))
        self.assertEqual([(r['results'][0]['locator'], r['results'][0]['target']) for r in rows],
                         [('TagX', 0x1004), ('Tail', 0x1008)])
        classic, = audit.audit(self.source, self.dll.parent, 'classic')
        self.assertEqual(classic['results'][0]['target'], 0x100c)
        path.write_bytes(image(bytes.fromhex('AA BB CC 99 21 DE AD BE 32'), []))
        rows = audit.audit(self.source, self.dll.parent, 'X')
        self.assertTrue(all(not r['group_resolved'] for r in rows))
        self.assertIn('entire group unresolved', audit.findings(rows)[0][0])
        header = self.source / 'culling_sites.h'
        header.write_text(header.read_text(encoding='utf-8').replace('Tail,3,0,{0x31}', 'Tail,-1,0,{0x21}'),
                          encoding='utf-8')
        rows = audit.audit(self.source, self.dll.parent, 'X')
        self.assertIn('overlaps', audit.findings(rows)[0][0])
        self.assertTrue(all(not r['group_resolved'] for r in rows))

    def test_primary_vtable_slot_prologue_and_scanned_target(self):
        code = bytes.fromhex('BA 01 EF 00 BA 02 EF 00')
        self.dll.write_bytes(with_rtti(image(code, [(0x1000, 0x1004), (0x1004, 0x1008)]), [0x1004, 0x1000]))
        loaded = audit.Image(self.dll)
        self.assertEqual(loaded.slot_targets('.?AVFixture@@', 0), [0x1004])
        self.assertEqual(loaded.slot_targets('.?AVFixture@@', 1), [0x1000])
        self.assertEqual(loaded.slot_targets('.?AVFixture@@', 2), [])
        row = dict(signature='BA ? EF', owner='.?AVFixture@@', slot=0, prefix=True, hook=True, checked=True)
        result = {}
        audit.line_result(row, loaded, result)
        self.assertNotIn('error', result)
        self.assertEqual(result['rva'], 0x1004)
        audit.line_result(dict(row, signature='BA 01 EF'), loaded, result)
        self.assertIn('found 0', result['error'])
        result = {}
        audit.line_result(dict(row, prefix=False, signature='BA 01 EF'), loaded, result)
        self.assertIn('differs from primary vtable slot', result['error'])


if __name__ == '__main__':
    unittest.main()
