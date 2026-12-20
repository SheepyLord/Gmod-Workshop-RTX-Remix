"""RTX Water on maps with a whole sea of water (ADR 0396). See test_rtx_water_large.py.md."""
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
PATCH = 'packages/fixes/licenses/oversized-skinning/rtxwater/rtxwater-large-water.patch'


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class LargeWaterTests(unittest.TestCase):
    def run_lua(self, scenario):
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('rtx_water_large_harness.lua')), str(WATER),
                                 scenario], cwd=REPO, capture_output=True, encoding='utf8', errors='replace', timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_a_whole_sea_is_found_without_tiles_and_answers_where_its_water_is(self):
        # gm_thermae: Lua built 352,240 tiles before it sent the faces to the core, which never used them.
        self.run_lua('discover')

    def test_a_pools_tiles_are_built_when_lua_draws_it(self):
        self.run_lua('small')

    def test_the_core_with_the_large_water_patch_takes_the_whole_sea(self):
        # gm_thermae: refused at 8,192 tiles, the water fell back to Lua's rings.
        self.run_lua('native_large')

    def test_an_older_core_is_sent_no_more_than_before(self):
        self.run_lua('native_old_core')

    def test_without_a_core_a_whole_sea_keeps_the_maps_faces(self):
        self.run_lua('no_core')


class LargeWaterRecordTests(unittest.TestCase):
    def test_the_large_water_patch_is_built_into_both_modules(self):
        patches = PINS['fixes']['rtxwater_patches']
        # After the fine-detail patch; ADR 0440's camera patch follows it.
        self.assertEqual(patches.index(PATCH), patches.index(PATCH.replace('large-water', 'fine-detail')) + 1)
        self.assertTrue((REPO / PATCH).is_file())
        builds = json.loads((RTXWATER / 'engine-lines/builds.json').read_text(encoding='utf-8'))
        for line in ('x86-64', 'classic'):
            with self.subTest(line=line):
                self.assertEqual(builds['delivery'][line]['patches'], patches)
                self.assertEqual(builds['delivery'][line]['patched_tree'], PINS['fixes']['rtxwater_tree'])

    def test_the_patch_keeps_open_water_cheap_and_tells_lua_its_tile_limit(self):
        text = (REPO / PATCH).read_text(encoding='utf-8')
        # Full tiles share one mask and build their walls when simulated; the module says how many tiles it takes.
        for needle in ('+const float* allWater()', '+\tvoid wallsOf(Tile& t) {', '+\t\tif (!t.walls) wallsOf(t);',
                       '"MaxTiles"', '+constexpr size_t InputVertices = 75000, Tiles = 1048576'):
            self.assertIn(needle, text, needle)
        self.assertNotIn('buildGhosts', re.sub(r'(?m)^-.*$', '', text))

    def test_lua_reads_the_cores_tile_limit(self):
        native = (WATER / 'cl_native.lua').read_text(encoding='utf-8')
        self.assertIn('RTXWaterNative.MaxTiles', native)
        self.assertNotIn('for _ in pairs(plane.tiles) do', native)
        surface = (WATER / 'cl_surface.lua').read_text(encoding='utf-8')
        self.assertIn('function S.EnsureTiles(limit)', surface)
        self.assertNotIn('local tile = plane.tiles[tileKey(floor(x / T), floor(y / T))]', surface)
