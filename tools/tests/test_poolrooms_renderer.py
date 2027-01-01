"""The gm_poolrooms remaster and the RTX path tracing box: Source shows the map as its author made it, and the path tracer
finds all of the remaster's again. Runs the shipped Lua under poolrooms_renderer_harness.lua, one scenario per process."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_glass_map import glua_to_lua, luajit  # noqa: E402  (GLua's continue to plain Lua; the LuaJIT found)

REPO = Path(__file__).resolve().parents[2]
ADDON = REPO / 'packages/fixes/garrysmod/garrysmod/addons/gm_poolrooms_rtx'
HARNESS = REPO / 'tools/tests/poolrooms_renderer_harness.lua'


@unittest.skipUnless(luajit(), 'LuaJIT is not installed')
class PoolroomsRendererTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        scratch = REPO / 'out/tmp'
        scratch.mkdir(parents=True, exist_ok=True)
        cls.folder = tempfile.TemporaryDirectory(prefix='poolrooms-renderer-', dir=scratch)
        for path in (ADDON / 'lua').rglob('*.lua'):
            (Path(cls.folder.name) / path.name).write_text(glua_to_lua(path.read_text(encoding='utf-8')), encoding='utf-8')

    @classmethod
    def tearDownClass(cls):
        cls.folder.cleanup()

    def run_lua(self, scenario):
        for order in ([], ['last']):  # the remaster's hook before RTX Water's, and after it
            with self.subTest(order=order):
                done = subprocess.run([luajit(), str(HARNESS), self.folder.name, str(ADDON), scenario, *order], cwd=REPO,
                                      capture_output=True, encoding='utf-8', errors='replace', timeout=60)
                self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
                self.assertIn('PASS ' + scenario, done.stdout)

    def test_a_session_that_never_switches_is_as_it_was(self):
        self.run_lua('traced')

    def test_floors_follow_individual_pool_settings_and_their_overrides(self):
        self.run_lua('per_body')

    def test_source_has_the_maps_look_and_the_way_back_the_remasters_at_once(self):
        self.run_lua('visit')

    def test_a_map_started_in_source_gets_the_remaster_with_the_first_traced_view(self):
        self.run_lua('source_start')

    def test_the_curved_tiles_keep_their_size_where_source_has_only_the_fixed_shaders(self):
        self.run_lua('fixed_only')

    def test_a_material_without_flags_after_the_reload(self):
        self.run_lua('no_flags')

    def test_a_switch_before_the_remaster_starts_and_a_quick_reversal(self):
        self.run_lua('early')

    def test_light_shafts_that_come_while_the_renderer_changes(self):
        self.run_lua('arrivals')

    def test_waves_switched_while_source_is_shown(self):
        self.run_lua('waves')

    def test_a_visit_sends_no_setting_so_a_later_choice_of_the_players_stays(self):
        self.run_lua('settings')

    def test_the_skys_near_fog_keeps_its_own_distance(self):
        self.run_lua('near_fog')

    def test_leaving_the_map_writes_no_material(self):
        self.run_lua('leaving')
        self.run_lua('leaving_traced')

    def test_the_menus_reload_while_source_is_shown(self):
        self.run_lua('menu_reload')

    def test_the_maps_water_without_rtx_water(self):
        self.run_lua('own_water')

    def test_a_guests_own_copy_takes_over_from_the_hosts(self):
        self.run_lua('guest')
        self.run_lua('guest_late')


if __name__ == '__main__':
    unittest.main()
