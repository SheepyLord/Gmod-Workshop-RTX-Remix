"""RTX Water's view from under the water (GitHub issue 46, ADR 0440). See test_rtx_water_underwater.py.md."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
WATER = REPO / 'packages/fixes/garrysmod/garrysmod/addons/rtx_water/lua/rtx_water'
RTXWATER = REPO / 'packages/fixes/licenses/oversized-skinning/rtxwater'
PINS = json.loads((REPO / 'tools/ci/pins.json').read_text(encoding='utf-8'))
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)
PATCH = 'packages/fixes/licenses/oversized-skinning/rtxwater/rtxwater-camera-medium.patch'


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class UnderwaterCameraTests(unittest.TestCase):
    def run_lua(self, scenario):
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('rtx_water_underwater_harness.lua')), str(WATER),
                                 scenario], cwd=REPO, capture_output=True, encoding='utf8', errors='replace', timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_a_view_in_the_water_puts_the_camera_in_the_water(self):
        # Without it Remix took the camera for one in air: from below, the sky black and the surface without its window.
        self.run_lua('in_water')

    def test_slime_counts_as_water(self):
        self.run_lua('in_slime')

    def test_a_view_in_air_leaves_the_camera_in_air(self):
        self.run_lua('out_of_water')

    def test_the_core_is_told_once_a_frame_and_flushed_each_time(self):
        self.run_lua('once_a_frame')

    def test_the_switch_leaves_the_camera_in_air(self):
        self.run_lua('switch_off')

    def test_a_core_without_the_function_is_only_flushed(self):
        self.run_lua('older_core')

    def test_nothing_is_sent_without_a_running_core(self):
        self.run_lua('core_off')


class UnderwaterCameraRecordTests(unittest.TestCase):
    def test_the_camera_patch_is_built_into_both_modules(self):
        patches = PINS['fixes']['rtxwater_patches']
        self.assertEqual(patches.count(PATCH), 1)
        self.assertTrue((REPO / PATCH).is_file())
        builds = json.loads((RTXWATER / 'engine-lines/builds.json').read_text(encoding='utf-8'))
        index = json.loads((REPO / 'packages/fixes/files.json').read_text(encoding='utf-8'))['files']
        for line in ('x86-64', 'classic'):
            with self.subTest(line=line):
                delivery = builds['delivery'][line]
                self.assertEqual(delivery['patches'], patches)
                self.assertEqual(delivery['patched_tree'], PINS['fixes']['rtxwater_tree'])
                self.assertEqual(delivery['shared_open_tree'], PINS['fixes']['rtxwater_tree'])
                # RTX Water compiles source/rtx_water, the Remix API's headers under public/ and premake5.lua. The fixes'
                # own source/ lies beside it and goes into nothing: it may change without a new build of RTX Water.
                for part in ('public', 'premake5.lua'):
                    self.assertEqual(delivery['fixes_tree'][part], PINS['fixes']['patched_tree'][part])
                entry = index[delivery['path']]
                self.assertEqual((entry['size'], entry['sha256']), (delivery['size'], delivery['sha256']))

    def test_the_patch_puts_the_camera_in_the_water_material_on_the_render_thread(self):
        text = (REPO / PATCH).read_text(encoding='utf-8')
        added = '\n'.join(line[1:] for line in text.splitlines() if line.startswith('+') and not line.startswith('+++'))
        # The fork's Version 5 (a7a2de7): the medium goes out with the material's jobs, before Flush hands them over.
        self.assertIn('void setCameraMedium(remixapi_MaterialHandle m) {', added)
        self.assertRegex(added, r'onRenderThread\(\[m\] \{[\s\S]*?SetCameraMediumMaterial\(&info\);\s*\}, m \? g_materialHash : 0\);')
        self.assertIn('REMIXAPI_STRUCT_TYPE_CAMERA_MEDIUM_INFO', added)
        # Out of the water before the material is destroyed; the Lua function and the stats it reports.
        self.assertIn('if (g_cameraMedium) setCameraMedium(nullptr);  // out of the water before it goes', added)
        self.assertIn('LUA_FUNCTION(Native_SetCameraInWater) {', added)
        self.assertIn('LUA->SetField(-2, "SetCameraInWater");', added)
        self.assertIn('LUA->SetField(-2, "cameraInWater");', added)
        self.assertIn('LUA->PushNumber(5); LUA->SetField(-2, "Version");', added)
        # Only the core's own source changes.
        self.assertEqual(sorted(set(re.findall(r'(?m)^\+\+\+ b/(\S+)', text))),
                         ['source/rtx_water/README.md', 'source/rtx_water/rtxwater.cpp'])

    def test_lua_tells_the_core_from_the_engines_answer_and_the_switch(self):
        native = (WATER / 'cl_native.lua').read_text(encoding='utf-8')
        self.assertIn('N.cvUnderwater = cvar("rtx_water_underwater_camera", "1",', native)
        self.assertIn('local inWater = N.cvUnderwater:GetBool() and bit.band(util.PointContents(EyePos()), LIQUID) ~= 0',
                      native)
        # In the water every frame (Remix forgets the medium when it clears its scene), in air once.
        self.assertIn('if inWater or N.inWater ~= false then', native)
        core = (WATER / 'cl_core.lua').read_text(encoding='utf-8')
        # The draw hook that calls N.Frame leaves out depth and sky passes: EyePos() is the main view's.
        self.assertRegex(core, r'hook\.Add\("PreDrawTranslucentRenderables", "RTXWater_Draw", function\(depth, sky\)\s*'
                               r'if depth or sky then return end')
        self.assertIn('RTXWaterNative.Stats().cameraInWater', core)


if __name__ == '__main__':
    unittest.main()
