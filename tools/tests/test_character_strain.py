"""Regression for the active brow gesture and its lowering (ADR 0771)."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest


TESTS = Path(__file__).resolve().parent
FILES = TESTS.parents[1] / 'packages/model-hotloader/mmd_hotloader/lua/mmdhl'
JIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


@unittest.skipUnless(JIT, 'LuaJIT is not installed')
class WristTests(unittest.TestCase):
    def test_brow_preserves_a_free_wrist_and_yields_to_a_tool(self):
        result = subprocess.run(
            [JIT, TESTS / 'character_strain_active.lua', TESTS / 'hotloader_active_harness.lua', FILES.as_posix()],
            capture_output=True, text=True, encoding='utf-8', errors='replace', timeout=60,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS brow_wrist', result.stdout)
