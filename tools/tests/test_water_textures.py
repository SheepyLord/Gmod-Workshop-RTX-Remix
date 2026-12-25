"""The tool that draws RTX Water's white water (tools/water_textures.py). See test_water_textures.py.md."""
import re
import struct
import sys
import tempfile
import unittest
import zlib
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'tools'))
try:
    import numpy as np
    import water_textures as wt
except ImportError as error:  # numpy, scipy, Pillow or xxhash is not installed
    wt, MISSING = None, str(error)

DATA = REPO / 'packages/fixes/garrysmod/garrysmod/addons/rtx_water/lua/rtx_water/cl_data.lua'


@unittest.skipIf(wt is None, 'needs numpy, scipy, Pillow and xxhash')
class WaterTexturesTests(unittest.TestCase):
    def test_the_tags_are_those_the_add_on_names(self):
        named = {n: (h, int(c)) for n, h, c in re.findall(
            r'texture = "rtx_water/(w_\w+)",\s*hash = "0x([0-9A-F]{16})",\s*crc = (\d+)', DATA.read_text(encoding='utf-8'))}
        with tempfile.TemporaryDirectory(dir=REPO / 'out' / 'tmp' if (REPO / 'out' / 'tmp').is_dir() else None) as folder:
            made = wt.make(Path(folder), ['wet'])
            self.assertEqual({n: named[n] for n in made}, made)
            for name, (_, crc) in made.items():
                file = Path(folder) / 'materials/rtx_water' / f'{name}.vtf'
                self.assertEqual(zlib.crc32(file.read_bytes()), crc)
            self.assertTrue((Path(folder) / 'textures/wet_a.dds').is_file())

    def test_bc4_keeps_each_value_within_a_seventh_of_its_blocks_range(self):
        rng = np.random.default_rng(1)
        image = rng.integers(0, 256, (16, 16), dtype=np.uint8)
        image[:4, :4] = 77
        blocks = wt.bc4(image)
        self.assertEqual(blocks.shape, (16, 8))
        for n, block in enumerate(blocks):
            a, b = int(block[0]), int(block[1])
            values = [a, b] + [((7 - i) * a + i * b) / 7 for i in range(1, 7)]
            bits = int.from_bytes(bytes(block[2:]), 'little')
            y, x = n // 4 * 4, n % 4 * 4
            for i in range(16):
                want = int(image[y + i // 4, x + i % 4])
                self.assertLessEqual(abs(values[bits >> 3 * i & 7] - want), (a - b) / 14 + 1)

    def test_a_cut_out_keeps_its_share_in_every_smaller_picture(self):
        hills = wt.noise(np.random.default_rng(2), 64, 24, 2)                      # flecks two pixels wide
        a = np.clip((hills - np.quantile(hills, .85)) * 9 + wt.REFERENCE, 0, 1).astype(np.float32)
        data = wt.colour_dds(np.ones((64, 64, 3), np.float32), a)
        self.assertEqual(data[:4], b'DDS ')
        mips = struct.unpack_from('<I', data, 28)[0]
        self.assertEqual(mips, 5)
        size = sum(max(64 >> i, 4) ** 2 for i in range(mips))
        self.assertEqual(len(data), 128 + size)
        # the second picture's alpha, read from its BC3 blocks
        at, share = 128 + 64 * 64, []
        for block in range(8 * 8):
            alpha0, alpha1 = data[at + block * 16], data[at + block * 16 + 1]
            bits = int.from_bytes(data[at + block * 16 + 2:at + block * 16 + 8], 'little')
            table = [alpha0, alpha1] + ([((7 - i) * alpha0 + i * alpha1) / 7 for i in range(1, 7)] if alpha0 > alpha1
                                        else [((5 - i) * alpha0 + i * alpha1) / 5 for i in range(1, 5)] + [0, 255])
            share += [table[bits >> 3 * i & 7] > 110 for i in range(16)]
        self.assertAlmostEqual(sum(share) / len(share), float((a > wt.REFERENCE).mean()), delta=.06)

    def test_normals_are_stored_as_the_renderer_reads_them(self):
        n = np.array([[[.3, -.5, .8]], [[0, 0, 1]], [[-.7, .1, .7]]])
        e = wt.octahedral(n) * 2 - 1
        x, y = (e[..., 0] + e[..., 1]) / 2, (e[..., 0] - e[..., 1]) / 2
        back = np.stack([x, y, 1 - abs(x) - abs(y)], -1)
        back /= np.linalg.norm(back, axis=-1, keepdims=True)
        np.testing.assert_allclose(back, n / np.linalg.norm(n, axis=-1, keepdims=True), atol=1e-6)


if __name__ == '__main__':
    unittest.main()
