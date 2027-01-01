"""Which ground the cover grid of the water measures for its bank (patches 0266 and 0270), read from the shader as the patches make it."""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import runtime_patch_text as patches

COVER = 'src/dxvk/shaders/rtx/pass/water/water_cover.comp.slang'


class WaterBankTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        shader = patches.rebuilt(COVER)
        cls.rays, cls.main = shader.split('void main(', 1)

    def test_the_beach_beside_water_that_ends_at_the_waterline_has_a_bank(self):
        # The kind is asked where the water was found, which may be the cell beside this one.
        found = self.main.index('hasWater = waterLoadPlane(position, height);\n  }')
        kind = self.main.index('const bool openWater = hasWater && waterLoadKind(position) == 0;')
        self.assertLess(found, kind)
        self.assertEqual(self.main.count('waterLoadKind('), 1)

    def test_every_cell_measures_its_own_ground(self):
        bank = self.main[self.main.index('if (openWater)'):]
        self.assertEqual(re.findall(r'traceBank(\w+)\((\w+)', bank), [('Depth', 'middle'), ('Beside', 'middle'), ('Beside', 'middle')])

    def test_a_second_ray_only_after_a_miss_beside_high_ground(self):
        beside = self.rays[self.rays.index('float traceBankBeside('):].split('\n}\n', 1)[0]
        steps = ('float depth = traceBankDepth(position, height);', 'if (higher > 0.0f && depth >= kWaterBankBelow)',
                 'depth = traceBankDepth(position, height, higher);', 'return depth;')
        places = [beside.index(step) for step in steps]
        self.assertEqual(places, sorted(places))
        self.assertEqual(beside.count('traceBankDepth('), 2)
        self.assertIn('const float higher = waterCalcHigherLook(depth, spacing);', self.main)


if __name__ == '__main__':
    unittest.main()
