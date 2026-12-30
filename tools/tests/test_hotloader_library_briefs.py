"""ADR 0514: the Model Hotloader's library keeps a brief of each character's manifest, not the manifest, and an index of
them between sessions; library.entries, with every whole manifest, is made only for another add-on that reads it.
Runs the shipped library.lua under LuaJIT on a disk of JSON text."""
import os
from pathlib import Path
import re
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
LUA = REPO / 'packages/model-hotloader/mmd_hotloader/lua'
TOPBR = REPO / 'packages/fixes/garrysmod/garrysmod/addons/remixbinary/lua/remixlua/cl/cl_rtx_topbr_conversion.lua'
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)
SCENARIOS = ('restart', 'damaged', 'written', 'whole', 'manifest', 'materials', 'planted', 'settings', 'on_demand', 'one_table', 'odd')


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class LibraryBriefsTests(unittest.TestCase):
    def test_scenarios(self):
        for scenario in SCENARIOS:
            with self.subTest(scenario=scenario):
                result = subprocess.run([LUAJIT, str(Path(__file__).with_name('hotloader_library_briefs_harness.lua')),
                                         str(LUA / 'mmdhl'), scenario], cwd=REPO, capture_output=True,
                                        encoding='utf8', errors='replace', timeout=60)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertIn('PASS ' + scenario, result.stdout)


class LibraryBriefsSourceTests(unittest.TestCase):
    def test_no_part_of_the_package_reads_the_whole_entries(self):
        # One read of library.entries decodes every manifest and keeps them, some 140 MB for a large library.
        pattern = re.compile(r'(?<!props\.)(?<!\bP\.)\blibrary\.(entries|Refresh)\b')  # (the props have entries of their own)
        readers = []
        for root in ('packages', 'companion', 'glass', 'fluid', 'fs_accel', 'vr'):
            for path in sorted((REPO / root).rglob('*.lua')):
                relative = path.relative_to(REPO).as_posix()
                if '/licenses/' in relative or '/source/' in relative or '/tests/' in relative or path == LUA / 'mmdhl/library.lua':
                    continue
                for number, line in enumerate(path.read_text(encoding='utf8').splitlines(), 1):
                    if pattern.search(line.split('--', 1)[0]):
                        readers.append(f'{relative}:{number}')
        # The fixes' imported game PBR falls back to it beside a Hotloader without library.Row.
        self.assertEqual([r.rsplit(':', 1)[0] for r in readers], [TOPBR.relative_to(REPO).as_posix()], readers)
        text = TOPBR.read_text(encoding='utf8')
        body = text[text.index('local function LibraryRow(id)'):]
        body = body[:body.index('\nend\n')]
        self.assertLess(body.index('library.Row(id)'), body.index('library.entries'))

    def test_licences_come_from_the_manifest(self):
        # The index shows a list. What a licence says before a model is shared or exported is read from the model.
        for name in ('ui.lua', 'workshop_export.lua'):
            text = (LUA / 'mmdhl' / name).read_text(encoding='utf8')
            calls = re.findall(r'mmdhl\.VrmSummary\(([^\n]*?)\)(?:\s|$)', text)
            self.assertTrue(calls, name)
            for call in calls:
                self.assertIn('library.Manifest(', call, name)


if __name__ == '__main__':
    unittest.main()
