"""What the RTX fixes and the material editor do with a new entity's materials, without waiting for the render thread."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest
REPO = Path(__file__).resolve().parents[2]
LUA = shutil.which('luajit') or str(Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe')
FIXES = REPO / 'packages/fixes/garrysmod/garrysmod/addons/remixbinary/lua/remixlua/cl'
EDITOR = REPO / 'packages/advanced-material-editor/!advanced_material_editor/lua/advmat'


@unittest.skipUnless(Path(LUA).is_file(), 'LuaJIT unavailable')
class MaterialPipelineTests(unittest.TestCase):
    def run_lua(self, harness, source):
        result = subprocess.run([LUA, str(REPO / 'tools/tests' / harness), str(FIXES / source)],
                                capture_output=True, text=True, timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS', result.stdout)

    def test_the_pipeline_and_new_entities(self):
        self.run_lua('material_pipeline_harness.lua', 'cl_material_pipeline.lua')

    def test_the_material_editor_and_new_entities(self):
        self.run_lua('advmat_refresh_harness.lua', EDITOR / 'cl_50_apply.lua')

    def test_the_blueflytrap_fix_and_new_entities(self):
        self.run_lua('bft_materials_harness.lua', 'cl_fix_bft_materials.lua')


if __name__ == '__main__':
    unittest.main()
