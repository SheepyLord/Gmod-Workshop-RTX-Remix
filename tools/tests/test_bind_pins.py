"""Verify the RTX fixes' bind-pins patch (the twentieth), its complete files and its SDK-free C++ regression."""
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

FOLDER = LICENSES / 'bind-pins'
PATCH = FOLDER / 'bind-pins.patch'
TREE = '69a0c30e59c7a63c74e427d931b6d8ccff17e6bc'


def blob_id(path):
    if not path.exists():
        return '0' * 40
    data = path.read_bytes().replace(b'\r\n', b'\n')
    return hashlib.sha1(b'blob ' + str(len(data)).encode('ascii') + b'\0' + data).hexdigest()


def between(source, start, end):
    at = source.index(start)
    return source[at:source.index(end, at)]


class BindPinsTests(unittest.TestCase):
    def test_patch_order_and_tree(self):
        pins = json.loads((REPO / 'tools/ci/pins.json').read_bytes())['fixes']
        patches = pins['patches']
        self.assertEqual([Path(p).stem for p in patches[17:20]], ['bind-cache', 'hook-entry', 'bind-pins'])
        self.assertEqual(patches[19], PATCH.relative_to(REPO).as_posix())
        if patches[-1] == patches[19]:
            self.assertEqual(pins['patched_tree']['source'], TREE)
        readme = (FOLDER / 'README.md').read_text(encoding='utf-8')
        self.assertIn(TREE, readme)
        self.assertIn('aacbae120bdb5207050bad7e4214f91b38ae8394', readme)
        self.assertNotIn('BUILT-MODULE', readme)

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
        with tempfile.TemporaryDirectory(prefix='bind-pins-patch-', dir=scratch) as directory:
            root = Path(directory)
            subprocess.run(['git', 'init', '--quiet', root], check=True)
            for part in ('source', 'tests'):
                shutil.copytree(FOLDER / part, root / part)
            for name, _, after in blocks:
                self.assertEqual(blob_id(root / name), after, name)
            subprocess.run(['git', '-C', root, 'apply', '--reverse', '--whitespace=nowarn', PATCH], check=True)
            for name, before, _ in blocks:
                self.assertEqual(blob_id(root / name), before, name)
        # The tracker before this patch is hook-entry's tree, which is bind-cache's copy of it.
        tracker = [before for name, before, _ in blocks if name == 'source/d3d9_texture_tracker.cpp']
        self.assertEqual(tracker, [blob_id(LICENSES / 'bind-cache/source/d3d9_texture_tracker.cpp')])

    def test_the_tracker_pins_scene_materials_only(self):
        tracker = (FOLDER / 'source/d3d9_texture_tracker.cpp').read_text(encoding='utf-8')
        read = between(tracker, 'static const std::shared_ptr<const MaterialFacts>& ReadMaterial(', '\n}\n')
        self.assertIn('const bool vguiGroup = group && std::strcmp(group, TEXTURE_GROUP_VGUI) == 0;', read)
        self.assertIn('BindDecisionCache::PinnedMaterial(\n        vguiGroup, name && '
                      'MaterialPipeline::MaterialFilter::IsNonSceneMaterialName(name));', read)
        unpinned = between(read, 'if (!pin) {', 'return facts;')
        self.assertIn('Reader().unpinned.Read(material, name, vguiGroup,', unpinned)
        self.assertIn('MaterialFacts{normalized, !vguiGroup && !normalized->nonScene}', unpinned)
        self.assertNotIn('s_materials', unpinned)
        self.assertLess(read.index('if (!pin) {'), read.index('s_materials.Read('))
        bind = between(tracker, 'void D3D9TextureTracker::SetCurrentMaterial(IMaterial* pMaterial) {', '\n}\n')
        self.assertIn('const auto& facts = ReadMaterial(pMaterial, &pinned);', bind)
        self.assertIn('hasBase2 = pinned ? LiveSampler(pMaterial, "$basetexture2", Reader().base2).texture != nullptr\n'
                      '                          : HasLiveTexture(pMaterial, "$basetexture2", Reader().base2);', bind)
        live = between(tracker, 'static bool HasLiveTexture(', '\n}\n')
        self.assertNotIn('ReadTexture', live)
        self.assertNotIn('IncrementReferenceCount', live)
        reader = between(tracker, 'static BindReader& Reader() {', '\n}\n')
        self.assertIn('reader->unpinned.Clear();', reader)
        self.assertIn('BindDecisionCache::TextFacts<IMaterial, MaterialFacts, 256> unpinned;', tracker)
        # F3: the identity check's debug line ends in a newline, not a literal backslash and n.
        self.assertIn('"Bind=\'%s\', GetCurrentMaterial=\'%s\', texture=0x%p\\n",', tracker)
        self.assertNotIn('texture=0x%p\\\\n', tracker)
        header = (FOLDER / 'source/bind_decision_cache.h').read_text(encoding='utf-8')
        facts = between(header, 'class TextFacts {', '\n};\n')
        self.assertNotIn('ReferenceCount', facts)

    @unittest.skipUnless(os.name == 'nt' and VS.is_dir(), 'MSVC x64 Build Tools unavailable')
    def test_standalone_regression(self):
        result = run_regression(FOLDER / 'tests/bind_pins_test.cpp')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS bind pins:', result.stdout)


if __name__ == '__main__':
    unittest.main()
