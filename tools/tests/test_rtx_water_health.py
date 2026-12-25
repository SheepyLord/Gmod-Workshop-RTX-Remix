"""GitHub issue 46: RTX Water's map faces not drawn, categories tried again, the self-check; calm by default. See the .md."""
import lzma
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

REPO = Path(__file__).resolve().parents[2]
SCRATCH = REPO / 'out' / 'tmp'  # AGENTS.md rule 9, whatever TEMP says
SCRATCH.mkdir(parents=True, exist_ok=True)
WATER = REPO / 'packages/fixes/garrysmod/garrysmod/addons/rtx_water'
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class WaterHealthTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        # the tag VTFs as the game reads them, unpacked from the stored .xz
        cls.tmp = tempfile.TemporaryDirectory(dir=SCRATCH)
        cls.tags = Path(cls.tmp.name)
        for p in (WATER / 'materials/rtx_water').glob('*.vtf.xz'):
            (cls.tags / p.name[:-len('.xz')]).write_bytes(lzma.decompress(p.read_bytes()))

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def run_lua(self, scenario):
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('rtx_water_health_harness.lua')),
                                 str(WATER / 'lua/rtx_water'), scenario, str(self.tags)],
                                cwd=REPO, capture_output=True, encoding='utf8', errors='replace', timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_the_self_checks_crc_is_zlibs_and_every_tag_has_its_own(self):
        self.run_lua('crc')

    def test_the_packages_tags_say_nothing(self):
        self.run_lua('tags_ok')

    def test_an_old_copy_of_a_tag_is_named_with_where_copies_are(self):
        self.run_lua('tags_copy')

    def test_the_maps_faces_are_not_drawn_while_rtx_water_draws_the_water(self):
        # The issue: a lost category or a tag from another copy left the faces drawn as the tag's grey noise.
        self.run_lua('faces')

    def test_categories_remix_refused_are_tried_again(self):
        self.run_lua('categories')

    def test_a_category_call_that_raises_is_a_refusal(self):
        self.run_lua('categories_error')

    def test_an_earlier_maps_hidden_water_comes_back_with_rtx_water_off(self):
        self.run_lua('recover')

    def test_water_is_calm_unless_the_player_or_the_map_asks_for_waves(self):
        # The user's request of 2026-12-19 (ADR 0430): Auto was Ripples, and gm_construct's built-in profile too.
        self.run_lua('calm')

    def test_how_much_light_the_water_throws_back_goes_with_its_type(self):
        self.run_lua('scattering')


if __name__ == '__main__':
    unittest.main()
