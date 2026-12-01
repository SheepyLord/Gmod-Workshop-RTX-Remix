"""Game render target use counts, deferred allocation and recorded clears (0128, 0129 and 0131)."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import runtime_patch_text as patches
from runtime_patch_unit import run_unit


class GameRenderTargetTests(unittest.TestCase):
    def test_use_counts_and_allocation_eligibility(self):
        run_unit('tests/rtx/unit/test_game_render_target.cpp',
                 'src/dxvk/rtx_render/rtx_game_render_target.h', 'src/d3d9/rtx_fork_render_target.h')

    def test_recorded_clears_match_eager_writes(self):
        run_unit('tests/rtx/unit/test_recorded_clear.cpp', 'src/d3d9/d3d9_recorded_clear.h',
                 include_dir=Path(__file__).resolve().with_name('recorded_clear_include'))

    def test_logging_defaults_off_and_deferred_allocation_defaults_on(self):
        options = patches.rebuilt('src/d3d9/rtx_fork_render_target_options.h')
        self.assertIn('RTX_OPTION("rtx", bool, logGameRenderTargetUse, false,', options)
        self.assertIn('RTX_OPTION("rtx", bool, deferGameRenderTargetMemory, true,', options)


if __name__ == '__main__':
    unittest.main()
