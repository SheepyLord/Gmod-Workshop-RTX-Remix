"""Verify the RTX fixes' rigid-groups patch (the twenty-fourth, ADR 0400), its complete files and its SDK-free C++
regression: a one-bone model's group of 32,768 vertices or more is drawn on the hardware path without a certificate."""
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

FOLDER = LICENSES / 'rigid-groups'
PATCH = FOLDER / 'rigid-groups.patch'
BEFORE = 'a882f07bcd48e1e3097aba5fb27f45ca2ffeb094'
TREE = 'f7570aba6037c7a0e1404263413c97a9702f1364'


def blob_id(path):
    if not path.exists():
        return '0' * 40
    data = path.read_bytes().replace(b'\r\n', b'\n')
    return hashlib.sha1(b'blob ' + str(len(data)).encode('ascii') + b'\0' + data).hexdigest()


def text(path):
    return path.read_bytes().decode('utf-8').replace('\r\n', '\n')


def between(source, start, end):
    at = source.index(start)
    return source[at:source.index(end, at)]


class RigidGroupsTests(unittest.TestCase):
    def test_patch_order_and_tree(self):
        pins = json.loads((REPO / 'tools/ci/pins.json').read_bytes())['fixes']
        patches = pins['patches']
        self.assertEqual(Path(patches[22]).stem, 'niknaks-fallback')
        self.assertEqual(patches[23], PATCH.relative_to(REPO).as_posix())
        if patches[-1] == patches[23]:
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
        with tempfile.TemporaryDirectory(prefix='rigid-groups-patch-', dir=scratch) as directory:
            root = Path(directory)
            subprocess.run(['git', 'init', '--quiet', root], check=True)
            for part in ('source', 'tests'):
                shutil.copytree(FOLDER / part, root / part)
            for name, _, after in blocks:
                self.assertEqual(blob_id(root / name), after, name)
            subprocess.run(['git', '-C', root, 'apply', '--reverse', '--whitespace=nowarn', PATCH], check=True)
            for name, before, _ in blocks:
                self.assertEqual(blob_id(root / name), before, name)

    def test_the_hooks_use_the_policy_at_both_places(self):
        hooks = text(FOLDER / 'source/HardwareSkinningHooks.cpp')
        # The certificate builder: a zero-bone vertex only in a one-bone model.
        builder = between(hooks, 'static bool VtxStripPalettesAreComplete(', '\n}\n')
        self.assertIn('OversizedSkinning::VertexBonesUsable(vertex->numBones, header->numbones)', builder)
        self.assertNotIn('vertex->numBones == 0', builder)
        # The draw: a certificate only for a model of several bones; every other check stays.
        palette = between(hooks, 'static bool GetAutomaticLargeMeshPaletteCount(', '\n}\n')
        self.assertIn('if (oversized && OversizedSkinning::NeedsPaletteCertificate(header->numbones)) {', palette)
        self.assertIn('certificate->fingerprint != LargeMeshStripFingerprint(group)', palette)
        self.assertIn('group->m_NumVertices > 65536', palette)
        self.assertIn('return !oversized || haveFirstStripMapping;', palette)
        # The inner hardware hook already uploads a one-bone model's bone for an automatic draw.
        self.assertIn('(pStudioHdr->numbones > 1 || (automaticLargeMesh && pStudioHdr->numbones == 1))', hooks)
        policy = text(FOLDER / 'source/oversized_skinning_policy.h')
        self.assertIn('constexpr bool NeedsPaletteCertificate(int modelBones) {\n    return modelBones != 1;', policy)
        self.assertIn('return vertexBones == 0 ? modelBones == 1 : vertexBones > 0 && vertexBones <= 3;', policy)
        # The limit itself is unchanged.
        self.assertIn('constexpr int SoftwareVertexLimit = 32768;', policy)

    @unittest.skipUnless(os.name == 'nt' and VS.is_dir(), 'MSVC x64 Build Tools unavailable')
    def test_standalone_regression(self):
        result = run_regression(FOLDER / 'tests/rigid_groups_test.cpp')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS rigid groups:', result.stdout)


if __name__ == '__main__':
    unittest.main()
