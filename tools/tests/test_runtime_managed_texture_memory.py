"""Managed texture release selection and the GMod launch default (patch 0125)."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import runtime_patch_text as patches
from runtime_patch_unit import run_unit


class ManagedTextureMemoryTests(unittest.TestCase):
    def test_release_selection(self):
        output = run_unit('tests/rtx/unit/test_managed_texture_memory.cpp', 'src/d3d9/d3d9_managed_memory.h')
        self.assertIn('managed texture memory policy: all checks passed', output)

    def test_long_idle_default_is_enabled_for_gmod(self):
        options = patches.added_lines(patches.read(patches.one_patch(125)), 'src/d3d9/d3d9_options.cpp')
        self.assertIn('config.getOption<uint32_t>("d3d9.managedTextureLongIdleSeconds",', options)
        self.assertIn('isGmod ? managed_memory::kDefaultLongIdleSeconds : 0u', options)


if __name__ == '__main__':
    unittest.main()
