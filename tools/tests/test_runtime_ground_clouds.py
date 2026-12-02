"""The reflection cloud dome over the Enhanced ground that glass and mirrors show (runtime patch 0135, ADR 0300)."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import runtime_patch_text as patches
from runtime_patch_unit import run_unit

HEADER = 'src/dxvk/shaders/rtx/pass/numos/numos_ground_clouds.h'
PSR = 'src/dxvk/shaders/rtx/pass/numos/numos_psr_sky.slangh'
OLD = 'ground = cloud.rgb + cloud.a * ground;'


class GroundCloudTests(unittest.TestCase):
    def test_share(self):
        """The fork's own test of the rule: an eye under the deck or under a roof's ground level gets none."""
        output = run_unit('tests/rtx/unit/test_numos_ground_clouds.cpp', HEADER)
        self.assertIn('all checks passed', output)

    def test_patch_replaces_the_whole_dome(self):
        patch = patches.read(patches.one_patch(135))
        # Before 0135 the PSR ground took the dome whole, clouds past the ground included.
        self.assertIn(OLD, patches.removed_lines(patch, PSR))
        added = patches.added_lines(patch, PSR)
        self.assertIn('numosGroundCloudShare(', added)
        self.assertIn('hit.originHeightKm', added)

    def test_psr_ground_takes_the_share(self):
        """The shader as the series leaves it: the dome only through the share, sampled only when it counts."""
        text = patches.rebuilt(PSR)
        self.assertNotIn(OLD, text)
        self.assertIn('#include "rtx/pass/numos/numos_ground_clouds.h"', text)
        share = text.index('const float cloudShare = ')
        sample = text.index('enhanced_sampleCloudDomeLutSmooth(', share)
        self.assertLess(text.index('if (cloudShare > 0.f) {', share), sample)
        self.assertIn('cloudShare * cloud.rgb + numosGroundCloudTransmittance(cloudShare, cloud.a) * ground', text)
        # The origin's height in the cloud frame and above the sky's ground, both layers with their tops.
        block = text[text.index('const float originCloudKm = '):text.index(';', share)]
        for argument in ('skyArgs.cameraWorldPosYUpKm.y + originKm.y', 'hit.originHeightKm',
                         'skyArgs.cloudAltitude + skyArgs.cloudThickness', 'skyArgs.cloudLayer2Enable != 0u',
                         'skyArgs.cloudLayer2Altitude + max(skyArgs.cloudLayer2Thickness, 1e-3f)'):
            self.assertIn(argument, block)


if __name__ == '__main__':
    unittest.main()
