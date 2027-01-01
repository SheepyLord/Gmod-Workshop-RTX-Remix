"""Scope of the G-buffer correction for broad, level water (patch 0269)."""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import runtime_patch_text as patches

SHADERS = 'src/dxvk/shaders/rtx/'
RESOLVE = SHADERS + 'algorithm/resolve.slangh'
OPTICS = SHADERS + 'pass/water/water_optics.h'


class WaterPrecisionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.patch = patches.read(patches.one_patch(269))
        cls.added = patches.added_lines(cls.patch, RESOLVE)

    def test_only_the_primary_water_pass(self):
        touched = {p for p in patches.file_blocks(self.patch) if p.startswith(SHADERS)}
        self.assertEqual(touched, {RESOLVE, OPTICS})
        guard = '#if defined(RAY_TRACING_PRIMARY_RAY) && !defined(GBUFFER_PSR) && defined(WATER_SIM_SAMPLE)'
        guarded = self.added.rsplit(guard, 1)[-1].split('#endif', 1)[0]
        self.assertIn(guard, self.added)
        self.assertIn('waterFlatHitWeight(', guarded)
        self.assertEqual(self.added.count('waterFlatHitWeight('), 1)
        self.assertNotIn('barycentricCoordinates', self.added)

    def test_glass_pools_roofs_and_sprites_keep_their_hits(self):
        before = self.added.split('const vec3 offset', 1)[0]
        for condition in ('cb.waterArgs.enableWater', 'surface.isAnimatedWater', '!surface.isSludge',
                          'TRANSLUCENT_SURFACE_MATERIAL_FLAG_SOLID_GLASS) == 0', 'surface.spriteSheetFPS == 0',
                          'surface.spriteSheetRows == 1', 'surface.spriteSheetCols == 1', '!textureCoordinateBoundsDefined(',
                          'rayInteraction.hitDistance > 0.0f', 'rayInteraction.coneRadius < kWaterFlatHitRadius',
                          'waterHasWideLevelFace(', 'weight > 0.0f', 'waterLoadKind(surfaceInteraction.position.xy) == 0'):
            self.assertIn(condition, before)

    def test_the_hit_and_texture_move_together_before_shading(self):
        block = patches.file_block(self.patch, RESOLVE)
        steps = ('translucentSurfaceMaterialCreate(', 'ray.origin + ray.direction * rayInteraction.hitDistance',
                 'waterFlatHitWeight(', 'vec3(delta.xy * weight, 0.0f)', 'waterSimCalcTextureShift(surfaceInteraction, offset)',
                 'surfaceInteraction.position.xy += offset.xy', 'translucentSurfaceMaterialInteractionCreate(')
        indices = [block.index(step) for step in steps]
        self.assertEqual(indices, sorted(indices))
        writes = re.findall(r'surfaceInteraction\.(\w+(?:\.\w+)?)\s*\+?=', self.added)
        self.assertEqual(writes, ['textureCoordinates', 'position.xy'])


if __name__ == '__main__':
    unittest.main()
