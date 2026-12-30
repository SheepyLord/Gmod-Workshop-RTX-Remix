"""Rows of a settings page in the narrow column of the spawn menu. See test_panel_rows.py.md."""
from pathlib import Path
import re
import subprocess
import unittest

from test_companion import LUAJIT, REPO

LUA = REPO / 'companion/nativeloader/lua'


class PanelRowsTests(unittest.TestCase):
    @unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
    def test_the_rows(self):
        for scenario in ('slider', 'knob', 'steady', 'choice', 'back', 'button', 'field', 'list', 'several', 'wide', 'strange'):
            with self.subTest(scenario=scenario):
                result = subprocess.run([LUAJIT, str(Path(__file__).with_name('panel_rows_harness.lua')), str(LUA), scenario], cwd=REPO,
                                        capture_output=True, encoding='utf8', errors='replace', timeout=60)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertIn('PASS ' + scenario, result.stdout)

    def test_every_page_gets_them(self):
        """PreparePanel gives each slider, choice and button of a page these rows, and every page of the tab goes through it."""
        i18n = (LUA / 'nativeloader/i18n.lua').read_text(encoding='utf-8')
        for call in ('rows.Slider(control)', 'rows.Choice(control, beside)', 'rows.Button(control)'):
            self.assertIn(call, i18n)
        menu = (LUA / 'autorun/client/nativeloader_menu.lua').read_text(encoding='utf-8')
        self.assertIn('if tab == TAB then build = readable_panel(build) end', menu)
        # a form inside a page is a page of its own
        for file in sorted([*(REPO / 'companion/nativeloader/lua').rglob('*.lua'), *(REPO / 'packages/fixes/garrysmod').rglob('*.lua'), *(REPO / 'glass/addon').rglob('*.lua'), *(REPO / 'fluid/addon').rglob('*.lua')]):
            text = file.read_text(encoding='utf-8', errors='replace')
            if re.search(r'vgui\.Create\(\s*["\']DForm["\']', text):
                with self.subTest(file=file.name):
                    self.assertIn('PreparePanel', text, 'a form inside a page that is not prepared')


if __name__ == '__main__':
    unittest.main()
