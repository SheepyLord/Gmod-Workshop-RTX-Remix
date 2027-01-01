"""Receiver ownership and clipping of wet marks. See test_character_shore.py.md."""
from pathlib import Path
import subprocess
import unittest

from test_rtx_water_quality import LUAJIT, REPO, WATER


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class WetMarks(unittest.TestCase):
    def check(self, case):
        script = Path(__file__).with_name('character_shore_marks.lua')
        result = subprocess.run([LUAJIT, str(script), str(WATER), case], cwd=REPO,
                                capture_output=True, encoding='utf8', errors='replace', timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + case, result.stdout)

    def test_two_drippers_share_and_refresh_one_puddle(self):
        self.check('still')

    def test_the_same_owner_can_wet_two_floors(self):
        self.check('floors')

    def test_rotation_and_reuse_of_a_moving_support(self):
        self.check('platform')

    def test_platforms_check_the_transformed_footprint_for_walls_and_dividers(self):
        self.check('platform_walls')

    def test_an_open_platform_admits_growth_then_stops_sweeping(self):
        self.check('platform_growth')

    def test_marks_stay_on_their_side_of_walls_and_edges(self):
        self.check('edges')

    def test_short_off_axis_and_subunit_walls_block_growth(self):
        self.check('walls')

    def test_refreshing_a_crossed_sole_preserves_wetness_while_the_other_dries(self):
        self.check('fade')

    def test_fading_soles_cannot_cut_a_rectangle_out_of_a_full_pool(self):
        self.check('pool')

    def test_the_last_drip_gives_a_covered_puddle_its_floor_back(self):
        self.check('rewet')

    def test_steady_drips_leave_room_to_confirm_moving_footprints(self):
        self.check('platform_budget')

    def test_foot_plants_on_a_moving_rotating_platform(self):
        self.check('planted')

    def test_a_notch_under_the_edge_has_no_surface_to_wet(self):
        self.check('notch')

    def test_crossing_fade_rates_keep_the_wetter_impression_visible(self):
        self.check('midfade')

    def test_crossed_steps_and_spots_share_coverage(self):
        self.check('overlap')

    def test_marks_and_meshes_stay_bounded(self):
        self.check('budget')


if __name__ == '__main__':
    unittest.main()
