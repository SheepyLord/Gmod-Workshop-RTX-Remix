"""What a player can turn down or off in RTX Water. See test_rtx_water_options.py.md."""
from pathlib import Path
import re
import subprocess
import unittest

from test_rtx_water_quality import LUAJIT, REPO, WATER

COMPANION = REPO / 'companion/nativeloader/lua'


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class WaterOptionsTests(unittest.TestCase):
    def run_lua(self, scenario):
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('rtx_water_options_harness.lua')), str(WATER),
                                 str(COMPANION), scenario], cwd=REPO, capture_output=True, encoding='utf8', errors='replace', timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_every_effect_has_a_number_and_one_large_switch(self):
        self.run_lua('share')

    def test_what_nobody_changed_stays_with_the_remix_menu(self):
        self.run_lua('renderer')

    def test_the_foam_in_detail_and_the_choice_that_sets_it(self):
        """Percent of the renderer's own numbers, a choice of four, and waves of the wind that are off for a new player."""
        self.run_lua('foam')

    def test_a_dragged_slider_writes_ten_times_a_second_at_most(self):
        self.run_lua('dragged')

    def test_an_older_or_a_slow_renderer(self):
        self.run_lua('older')

    def test_wetness_off_is_dry_at_once_and_leaves_nothing_running(self):
        self.run_lua('wet')

    def test_the_strength_is_the_renderers_where_it_has_one(self):
        self.run_lua('wetlook')

    def test_the_time_until_dry(self):
        self.run_lua('drying')

    def test_every_effect_has_its_control_on_the_page(self):
        self.run_lua('page')

    def test_the_table_is_loaded_before_what_asks_it(self):
        files = (WATER.parent / 'autorun/rtx_water.lua').read_text(encoding='utf-8')
        order = [files.index(f'"rtx_water/{name}.lua"') for name in ('cl_core', 'cl_options', 'cl_ripples', 'cl_wet', 'cl_menu')]
        self.assertEqual(order, sorted(order))

    def test_the_waters_of_the_map_and_the_players_word(self):
        self.run_lua('waters')

    def test_a_row_is_grey_when_and_only_when_it_does_nothing(self):
        self.run_lua('greys')


class WhoAsksTests(unittest.TestCase):
    def test_whoever_makes_an_effect_asks_whether_it_may(self):
        """The walk over the pages sees that a control moves its setting, not that anybody listens: once four rows did nothing, because the pages
        were delivered before the effects that ask. What the renderer makes is told to it (drawn); the rest asks W.Share("<id>")."""
        options = (WATER / 'cl_options.lua').read_text(encoding='utf-8')
        table = options[options.index('W.EFFECTS = {'):options.index('W.EFFECT = {}')]
        entries = re.split(r'\n\t\{ id = ', table)[1:]
        self.assertGreaterEqual(len(entries), 14)
        makers = '\n'.join(p.read_text(encoding='utf-8') for p in sorted(WATER.glob('*.lua')) if p.name not in ('cl_options.lua', 'cl_menu.lua'))
        effects = [(re.match(r'"(\w+)"', entry).group(1), 'drawn' in entry) for entry in entries]
        deaf = [name for name, drawn in effects if not drawn and f'Share("{name}")' not in makers]
        self.assertEqual(deaf, [], 'switches of the water page that nobody asks')


if __name__ == '__main__':
    unittest.main()
