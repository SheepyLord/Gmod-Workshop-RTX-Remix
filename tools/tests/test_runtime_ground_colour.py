"""The colour of the Enhanced sky's ground below the horizon (runtime patch 0136, ADR 0302)."""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import runtime_patch_text as patches

OPTION = '|rtx.atmosphere.numos.groundColor|float3|0.16, 0.21, 0.28|||'


class GroundColourTests(unittest.TestCase):
    def setUp(self):
        self.patch = patches.read(patches.one_patch(136))

    def test_option_and_default(self):
        added = patches.added_lines(self.patch, 'src/dxvk/rtx_render/rtx_numos.h')
        self.assertIn('RTX_OPTION("rtx.atmosphere.numos", Vector3, groundColor, Vector3(0.16f, 0.21f, 0.28f),', added)
        # The generated option table the fork's test_documentation compares with the runtime's own.
        self.assertIn(OPTION, patches.added_lines(self.patch, 'RtxOptions.md'))
        self.assertIn('`groundColor`', patches.added_lines(self.patch, 'docs/RemixNumosAPI.md'))

    def test_the_block_carries_it(self):
        night = patches.added_lines(self.patch, 'src/dxvk/shaders/rtx/pass/numos/numos_night.h')
        self.assertIn('vec3 groundAlbedo;', night)
        self.assertIn('inline vec3 numosGroundAlbedo(vec3 color)', night)
        host = patches.added_lines(self.patch, 'src/dxvk/rtx_render/rtx_numos.cpp')
        self.assertIn('static_assert(sizeof(NumosNightArgs) == 112);', host)
        self.assertIn('night.groundAlbedo = numosGroundAlbedo(', host)
        self.assertIn('RtxNumos::groundColor()', host)
        unit = patches.added_lines(self.patch, 'tests/rtx/unit/test_enhanced_sky.cpp')
        self.assertIn('offsetof(NumosNightArgs, groundAlbedo) == 96', unit)

    def test_ground_takes_the_colour(self):
        """As the series leaves them: the ground's albedo is the host's colour, passed by both of its callers."""
        ground = patches.rebuilt('src/dxvk/shaders/rtx/pass/numos/numos_ground.slangh')
        self.assertIn('float3 numosBareGround(float3 origin, NumosGroundHit hit, enhanced_AtmosphereArgs args, float3 albedo)',
                      ground)
        self.assertIn('return albedo * (sunIrradiance', ground)
        self.assertNotIn('return args.groundAlbedo *', ground)
        psr = patches.rebuilt('src/dxvk/shaders/rtx/pass/numos/numos_psr_sky.slangh')
        self.assertIn('numosBareGround(originKm, hit, skyArgs, numosNight.groundAlbedo)', psr)
        composite = patches.added_lines(self.patch, 'src/dxvk/shaders/rtx/pass/composite/composite_sky.slangh')
        self.assertIn('numosBareGround(0.xxx, hit, skyArgs, numosNight.groundAlbedo)', composite)
        # No caller is left on the old three-argument form.
        three = re.compile(r'numosBareGround\(\s*[^(),]+,\s*[^(),]+,\s*[^(),]+\)')
        self.assertIsNone(three.search(psr), 'numos_psr_sky.slangh')
        self.assertIsNone(three.search(composite), 'composite_sky.slangh')


if __name__ == '__main__':
    unittest.main()
