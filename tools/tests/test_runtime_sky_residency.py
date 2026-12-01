"""Inactive sky resources and the live release option (patch 0130)."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import runtime_patch_text as patches
from runtime_patch_unit import run_unit


class SkyResidencyTests(unittest.TestCase):
    def test_inactive_sky_timers(self):
        run_unit('tests/rtx/unit/test_sky_residency.cpp',
                 'src/dxvk/rtx_render/rtx_fork_sky_residency.h', 'src/dxvk/rtx_render/rtx_sky_mode.h')

    def test_release_defaults_on(self):
        options = patches.added_lines(patches.read(patches.one_patch(130)), 'src/dxvk/rtx_render/rtx_atmosphere.h')
        self.assertIn('RTX_OPTION("rtx.atmosphere", bool, releaseInactiveSky, true,', options)


if __name__ == '__main__':
    unittest.main()
