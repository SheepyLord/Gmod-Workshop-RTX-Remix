"""Verify the RTX fixes' rigid-hardware patch (the twenty-fifth, ADR 0401), its complete files and its SDK-free C++
regression: a model of one bone is drawn on the engine's hardware path even with mat_softwareskin 1."""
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

FOLDER = LICENSES / 'rigid-hardware'
PATCH = FOLDER / 'rigid-hardware.patch'
BEFORE = 'f7570aba6037c7a0e1404263413c97a9702f1364'
TREE = 'e3480b603c39a57c2036cfbfa421c019aeb21745'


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


class RigidHardwareTests(unittest.TestCase):
    def test_patch_order_and_tree(self):
        pins = json.loads((REPO / 'tools/ci/pins.json').read_bytes())['fixes']
        patches = pins['patches']
        self.assertEqual(Path(patches[23]).stem, 'rigid-groups')
        self.assertEqual(patches[24], PATCH.relative_to(REPO).as_posix())
        if patches[-1] == patches[24]:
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
        with tempfile.TemporaryDirectory(prefix='rigid-hardware-patch-', dir=scratch) as directory:
            root = Path(directory)
            subprocess.run(['git', 'init', '--quiet', root], check=True)
            for part in ('source', 'tests'):
                shutil.copytree(FOLDER / part, root / part)
            for name, _, after in blocks:
                self.assertEqual(blob_id(root / name), after, name)
            subprocess.run(['git', '-C', root, 'apply', '--reverse', '--whitespace=nowarn', PATCH], check=True)
            for name, before, _ in blocks:
                self.assertEqual(blob_id(root / name), before, name)

    def test_the_hook_switches_the_bit_for_its_draw_only(self):
        hooks = text(FOLDER / 'source/HardwareSkinningHooks.cpp')
        final = between(hooks, 'Define_method_Hook(__int64, R_StudioRenderFinal, void*,', '\n}\n')
        # The byte comes from the policy, from the engine's byte (a nested draw's too) and the header's bone count.
        self.assertIn('RigidDraw::DrawByte(rigidEnabled,', final)
        self.assertIn('StudioDrawPolicy::HeaderBoneCount(_this, EngineLine::StudioHdrOffset), engineConfig24);', final)
        self.assertIn('previousEngineConfig24 >= 0', final)
        self.assertIn('GlobalConvars::r_hwskin_rigid && GlobalConvars::r_hwskin_rigid->GetBool()', final)
        # It is put back in the hook's __finally, after the trampoline, with the nesting state.
        after = final[final.index('R_StudioRenderFinal_trampoline()'):]
        finally_block = after[after.index('} __finally {'):]
        self.assertIn('rigidConfig[RigidDraw::ConfigSoftwareSkinByte] = rigidEntryConfig24;', finally_block)
        self.assertIn('g_rigidEngineConfig24 = previousEngineConfig24;', finally_block)
        # A read that faults leaves the draw as the engine set it.
        self.assertIn('} __except(EXCEPTION_EXECUTE_HANDLER) {\n        rigidConfig = nullptr;', final)
        self.assertIn('static thread_local int g_rigidEngineConfig24 = -1;', hooks)

    def test_the_switch_and_the_header_read(self):
        convars = text(FOLDER / 'source/globalconvars.cpp')
        # On by default, and not archived: each start draws rigid models the default way.
        self.assertRegex(convars, r'r_hwskin_rigid = CreateOrFindConVar\("r_hwskin_rigid", "1",\s*"[^;]*", 0\);')
        self.assertIn('static ConVar* r_hwskin_rigid;', text(FOLDER / 'source/globalconvars.h'))
        policy = text(FOLDER / 'source/rigid_draw_policy.h')
        self.assertIn('constexpr int ConfigSoftwareSkinByte = 0x24;', policy)
        self.assertIn('constexpr unsigned char SoftwareSkinBit = 0x02;', policy)
        self.assertIn('return (enabled && modelBones == 1) ? static_cast<unsigned char>(engineByte & ~SoftwareSkinBit) '
                      ': engineByte;', policy)
        studio = text(FOLDER / 'source/studio_draw_policy.h')
        # The lighting hook keeps its renderable check; the header read is shared.
        bone_count = between(studio, 'inline int BoneCount(', '\n}\n')
        self.assertIn('if (!clientRenderable) {\n        return -1;', bone_count)
        self.assertIn('return HeaderBoneCount(studioRender, studioHdrOffset);', bone_count)
        self.assertIn('inline int HeaderBoneCount(const void* studioRender, std::size_t studioHdrOffset)', studio)

    @unittest.skipUnless(os.name == 'nt' and VS.is_dir(), 'MSVC x64 Build Tools unavailable')
    def test_standalone_regression(self):
        result = run_regression(FOLDER / 'tests/rigid_hardware_test.cpp')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS rigid hardware:', result.stdout)


if __name__ == '__main__':
    unittest.main()
