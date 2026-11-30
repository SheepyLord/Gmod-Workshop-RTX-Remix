"""The per-buffer lock decisions and their runtime defaults (patch 0127)."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import runtime_patch_text as patches
from runtime_patch_unit import run_unit


class BufferLockTests(unittest.TestCase):
    def test_buffer_lock_decisions(self):
        run_unit('tests/rtx/unit/test_buffer_lock.cpp', 'src/d3d9/rtx_fork_buffer_lock.h')

    def test_scoped_waits_default_on_and_logging_defaults_off(self):
        options = patches.rebuilt('src/d3d9/rtx_fork_buffer_lock_options.h')
        self.assertIn('RTX_OPTION("rtx", bool, usePerBufferLockWait, true,', options)
        self.assertIn('RTX_OPTION("rtx", bool, logBufferLockStats, false,', options)


if __name__ == '__main__':
    unittest.main()
