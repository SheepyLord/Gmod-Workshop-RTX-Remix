"""AME's mounted DDS preview and profile seeding, including a bounded short-read failure."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class MountedDdsTests(unittest.TestCase):
    def test_mounted_preview(self):
        script = Path(__file__).with_name('ame_mounted_dds_harness.lua')
        path = REPO / 'packages/advanced-material-editor/!advanced_material_editor/lua/advmat/cl_28_rtx_enhance.lua'
        for missing in ('0', '-1', '4294967295', 'nil'):
            with self.subTest(missing=missing):
                run = subprocess.run([LUAJIT, script, path, missing], capture_output=True, text=True, timeout=30)
                self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
                self.assertIn('PASS mounted DDS', run.stdout)


if __name__ == '__main__':
    unittest.main()
