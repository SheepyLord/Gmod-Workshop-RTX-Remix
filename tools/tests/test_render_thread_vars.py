"""Verify the RTX fixes' render-thread-vars patch (the twenty-second), its complete files and its SDK-free C++ regression."""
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

FOLDER = LICENSES / 'render-thread-vars'
PATCH = FOLDER / 'render-thread-vars.patch'
BEFORE = '6a473f8dd6d6ee760e008eb390b41dacb3be5656'
TREE = '36a904743cf8db2cce1a886c0a9a4c1060afdf2d'
# The engine's searching lookups: a call of either on a material reaches the shared symbol search.
SEARCH = re.compile(r'(?<![\w:])\w+(?:->|\.)FindVar(?:Fast)?\(\s*(?:"\$|[A-Za-z_]\w*\s*,\s*&)')


def blob_id(path):
    if not path.exists():
        return '0' * 40
    data = path.read_bytes().replace(b'\r\n', b'\n')
    return hashlib.sha1(b'blob ' + str(len(data)).encode('ascii') + b'\0' + data).hexdigest()


def between(source, start, end):
    at = source.index(start)
    return source[at:source.index(end, at)]


class RenderThreadVarsTests(unittest.TestCase):
    def test_patch_order_and_tree(self):
        pins = json.loads((REPO / 'tools/ci/pins.json').read_bytes())['fixes']
        patches = pins['patches']
        self.assertEqual(Path(patches[20]).stem, 'engine-lines')
        self.assertEqual(patches[21], PATCH.relative_to(REPO).as_posix())
        if patches[-1] == patches[21]:
            self.assertEqual(pins['patched_tree']['source'], TREE)
        readme = (FOLDER / 'README.md').read_text(encoding='utf-8')
        self.assertIn(TREE, readme)
        self.assertIn(BEFORE, readme)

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
        with tempfile.TemporaryDirectory(prefix='render-thread-vars-patch-', dir=scratch) as directory:
            root = Path(directory)
            subprocess.run(['git', 'init', '--quiet', root], check=True)
            for part in ('source', 'tests'):
                shutil.copytree(FOLDER / part, root / part)
            for name, _, after in blocks:
                self.assertEqual(blob_id(root / name), after, name)
            subprocess.run(['git', '-C', root, 'apply', '--reverse', '--whitespace=nowarn', PATCH], check=True)
            for name, before, _ in blocks:
                self.assertEqual(blob_id(root / name), before, name)

    def test_no_material_lookup_bypasses_the_helper(self):
        # Every material variable lookup in the patched files goes through RenderThreadVars; the bind cache's
        # SamplerLookup (FindVarFast, then FindVar) is reached only on the main thread.
        for path in sorted((FOLDER / 'source').rglob('*.cpp')):
            with self.subTest(path=path.relative_to(FOLDER).as_posix()):
                text = path.read_text(encoding='utf-8')
                self.assertEqual(SEARCH.findall(text), [])
                # A lookup by name that may load: FindMaterial(..., false) only through the helper.
                self.assertNotRegex(text, r'materials->FindMaterial\([^;]*,\s*false\s*\)')
                self.assertIn('#include "', text)
                self.assertRegex(text, r'#include "(\.\./)*render_thread_vars\.h"')
        tracker = (FOLDER / 'source/d3d9_texture_tracker.cpp').read_text(encoding='utf-8')
        sampler = between(tracker, 'static IMaterialVar* SamplerVar(', '\n}\n')
        self.assertIn('if (RenderThreadVars::OnMainThread()) return lookup.Find(material, name);', sampler)
        self.assertIn('RenderThreadVars::Walk(material, name, RenderThreadVars::ThreadSymbols())', sampler)
        self.assertEqual(tracker.count('lookup.Find(material, name)'), 1)
        self.assertEqual(tracker.count('SamplerVar(material, name, lookup)'), 2)
        module = (FOLDER / 'source/module.cpp').read_text(encoding='utf-8')
        opened = between(module, 'GMOD_MODULE_OPEN() {', 'CheckEngineLine()')
        self.assertIn('RenderThreadVars::RecordMainThread();', opened)
        header = (FOLDER / 'source/render_thread_vars.h').read_text(encoding='utf-8')
        walk = between(header, 'auto Walk(', '\n}\n')
        self.assertNotIn('FindVar', walk)
        self.assertIn('GetNameAsSymbol()', walk)
        self.assertIn('!material->IsPrecached()', walk)
        found = between(header, 'auto FindMaterial(', '\n}\n')
        self.assertIn('if (!OnMainThread() && !system->IsMaterialLoaded(name)) return nullptr;', found)

    @unittest.skipUnless(os.name == 'nt' and VS.is_dir(), 'MSVC x64 Build Tools unavailable')
    def test_standalone_regression(self):
        result = run_regression(FOLDER / 'tests/render_thread_vars_test.cpp')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS render-thread vars:', result.stdout)


if __name__ == '__main__':
    unittest.main()
