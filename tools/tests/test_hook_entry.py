"""Verify the RTX fixes' hook-entry patch, its scan sites and its SDK-free C++ regression."""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

from test_fixes_native_inputs import LICENSES, REPO, VS, run_regression

FOLDER = LICENSES / 'hook-entry'
PATCH = FOLDER / 'hook-entry.patch'
TREE = 'aacbae120bdb5207050bad7e4214f91b38ae8394'


def blob_id(path):
    if not path.exists():
        return '0' * 40
    data = path.read_bytes().replace(b'\r\n', b'\n')
    return hashlib.sha1(b'blob ' + str(len(data)).encode('ascii') + b'\0' + data).hexdigest()


class HookEntryTests(unittest.TestCase):
    def test_patch_order_and_tree(self):
        pins = json.loads((REPO / 'tools/ci/pins.json').read_bytes())['fixes']
        patches = pins['patches']
        self.assertEqual([Path(p).stem for p in patches[17:19]], ['bind-cache', 'hook-entry'])
        self.assertEqual(patches[18], PATCH.relative_to(REPO).as_posix())
        if patches[-1] == patches[18]:
            self.assertEqual(pins['patched_tree']['source'], TREE)
        self.assertIn(TREE, (FOLDER / 'README.md').read_text(encoding='utf-8'))

    def test_complete_files_match_both_sides_of_the_patch(self):
        copies = {p.relative_to(FOLDER).as_posix() for part in ('source', 'tests')
                  for p in (FOLDER / part).rglob('*') if p.is_file()}
        patch = PATCH.read_text(encoding='utf-8')
        blocks = re.findall(r'^diff --git a/(\S+) b/\1\n(?:new file mode \d+\n)?'
                            r'index ([0-9a-f]{40})\.\.([0-9a-f]{40})', patch, re.M)
        self.assertEqual(len(blocks), patch.count('diff --git '))
        self.assertEqual({name for name, _, _ in blocks}, copies)
        scratch = REPO / 'out/tmp'
        scratch.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix='hook-entry-patch-', dir=scratch) as directory:
            root = Path(directory)
            subprocess.run(['git', 'init', '--quiet', root], check=True)
            for part in ('source', 'tests'):
                shutil.copytree(FOLDER / part, root / part)
            for name, _, after in blocks:
                self.assertEqual(blob_id(root / name), after, name)
            # Reverse the actual hunks, including tests/ which the module build omits.
            subprocess.run(['git', '-C', root, 'apply', '--reverse', '--whitespace=nowarn', PATCH], check=True)
            for name, before, _ in blocks:
                self.assertEqual(blob_id(root / name), before, name)

    def test_scanned_functions_use_the_entry_check(self):
        names = {
            'prop_fixes.cpp': ['R_StudioSetupSkinAndLighting', 'R_StudioSetupSkinAndLighting', 'R_StudioDrawDynamicMesh'],
            'HardwareSkinningHooks.cpp': ['R_StudioCreateSingleMesh', 'R_StudioDrawGroupHWSkin', 'R_StudioRenderFinal',
                                          'R_StudioProcessFlexedMesh', 'R_StudioDrawEyeball'],
            'culling_fixes.cpp': ['R_RecursiveWorldNode', 'R_RecursiveWorldNodeNoCull', 'CViewRender::ShouldForceNoVis',
                                  'R_CullBox (client)', 'R_CullBox (engine)', 'CM_BoxVisible'],
            'modelload_fixes.cpp': ['CMDLCache::Flush', 'CQueuedLoader::AddJob'],
        }
        for file, expected in names.items():
            source = (FOLDER / 'source' / file).read_text(encoding='utf-8')
            self.assertCountEqual(re.findall(r'ScanFunctionEntry\([^;]*?"([^"]+)"', source), expected, file)
        prop = (FOLDER / 'source/prop_fixes.cpp').read_text(encoding='utf-8')
        self.assertRegex(prop, r'if \(!R_StudioSetupSkinAndLighting\)\s+R_StudioSetupSkinAndLighting = '
                               r'ScanFunctionEntry\(studiorenderdll,\s+HookEntry::EarlierSkinAndLightingX64,\s*'
                               r'"R_StudioSetupSkinAndLighting", HookEntry::Unwind::Required\)')

    @unittest.skipUnless(os.name == 'nt' and VS.is_dir(), 'MSVC x64 Build Tools unavailable')
    def test_standalone_regression(self):
        result = run_regression(FOLDER / 'tests/hook_entry_test.cpp')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS hook entry:', result.stdout)


if __name__ == '__main__':
    unittest.main()
