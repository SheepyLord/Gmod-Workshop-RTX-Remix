"""The shaders packed in d3d9.dll (runtime patch 0264, ADR 0750)."""
import hashlib
import random
import struct
import subprocess
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import packed_unit  # noqa: E402
import runtime_patch_text as patches  # noqa: E402

FORM = ('src/spirv/spirv_packed.cpp', 'src/spirv/spirv_packed.h')
UNIT_TEST = 'tests/rtx/unit/test_spirv_packed.cpp'
PACKER = 'tools/spirv-pack/spirv_pack.cpp'
WRITER = 'scripts-common/shader_xxd.py'
HEAD = struct.Struct('<4sIII32s')


def shader(seed, words=20000):
    """Words of a module's outline: its head, then instructions whose ids go up."""
    rng = random.Random(seed)
    code, last = [0x07230203, 0x00010500, 0, 100000, 0], 1
    while len(code) < words:
        last += 1
        code += [5 << 16 | rng.choice((65, 129, 133)), rng.randrange(20), last, max(1, last - rng.randrange(1, 40)), max(1, last - rng.randrange(1, 9))]
    return struct.pack(f'<{len(code)}I', *code)


class PackedShaderTests(unittest.TestCase):
    def test_the_forks_own_test(self):
        """Any words come back; damaged ones are refused and nothing is written outside."""
        done = subprocess.run([str(packed_unit.build(self, 'test_spirv_packed', UNIT_TEST, *FORM))], capture_output=True, text=True, timeout=120)
        self.assertEqual((done.returncode, done.stdout.strip()), (0, 'All packed shader tests passed.'), done.stderr)

    def test_the_packer(self):
        """It packs a shader under the digest of its contents, and finds and proves it in a file, as in a built d3d9.dll."""
        packer = packed_unit.build(self, 'spirv-pack', PACKER, *FORM)
        root = packer.parent
        packed, listed = [], []
        dll = bytearray(4096)
        for name, code in (('a', shader(1)), ('b', shader(2, 60))):
            (root / f'{name}.spv').write_bytes(code)
            done = subprocess.run([str(packer), 'pack', f'{name}.spv', f'{name}.packed'], cwd=root, capture_output=True, text=True)
            self.assertEqual(done.returncode, 0, done.stderr)
            data = (root / f'{name}.packed').read_bytes()
            magic, words, frame, zero, digest = HEAD.unpack_from(data)
            self.assertEqual((magic, words * 4, HEAD.size + frame, zero, digest), (b'SPZ1', len(code), len(data), 0, hashlib.sha256(code).digest()))
            packed.append(len(data))
            dll += bytes(-len(dll) % 8)
            listed.append(f'{digest.hex()} {len(code)} {len(dll)}\n')
            dll += data
        self.assertLess(packed[0], 20000 * 4 / 3)
        dll += bytes(-len(dll) % 8) + b'SPZ1' + bytes(500)                    # the mark alone is no shader

        def check():
            (root / 'like_a.dll').write_bytes(dll)
            return subprocess.run([str(packer), 'check', 'like_a.dll', 'list'], cwd=root, capture_output=True, text=True)
        done = check()
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertEqual((root / 'list').read_text(), ''.join(listed))
        dll[4096 + HEAD.size + 200] ^= 4
        self.assertEqual(check().returncode, 1)
        (root / 'nothing').write_bytes(bytes(9000))
        self.assertEqual(subprocess.run([str(packer), 'check', 'nothing'], cwd=root, capture_output=True).returncode, 1)
        self.assertEqual(subprocess.run([str(packer), 'pack', 'missing.spv', 'x'], cwd=root, capture_output=True).returncode, 2)

    def test_the_build_uses_it(self):
        """The header's writer compares the packer's digest with its own; a newer packer writes every header again."""
        patch = patches.read(patches.one_patch(264))
        writer = patches.added_lines(patch, WRITER)
        self.assertIn("packed[16:48].hex() != digest", writer)
        self.assertIn('f"inline const uint{8 * size}_t {shared_name}[] = {{"', writer)
        self.assertIn('tools.append(args.packer)', patches.added_lines(patch, 'scripts-common/compile_shaders.py'))


if __name__ == '__main__':
    unittest.main()
