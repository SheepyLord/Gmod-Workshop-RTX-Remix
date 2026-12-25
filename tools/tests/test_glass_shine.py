"""How glass shines: the renderer's settings on the Glass settings page. See test_glass_shine.py.md."""
from pathlib import Path
import subprocess
import unittest

from test_companion import LUAJIT, REPO


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class GlassShineTests(unittest.TestCase):
    def test_each_setting_reaches_its_option_and_only_when_changed(self):
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('glass_shine_harness.lua')), str(REPO / 'glass/addon/lua'),
                                 str(REPO / 'companion/nativeloader/lua')], cwd=REPO, capture_output=True, encoding='utf8', errors='replace', timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS', result.stdout)

    def test_the_page_and_the_client_load_it(self):
        autorun = (REPO / 'glass/addon/lua/autorun/nlglass.lua').read_text(encoding='utf-8')
        self.assertIn('"shine"', autorun)
        self.assertLess(autorun.index('nlglass/i18n.lua'), autorun.index('nlglass/shine.lua'))
        self.assertLess(autorun.index('nlglass/shine.lua'), autorun.index('nlglass/menu.lua'))
        self.assertIn('NLGlass.Shine.Rows(panel)', (REPO / 'glass/addon/lua/nlglass/menu.lua').read_text(encoding='utf-8'))


if __name__ == '__main__':
    unittest.main()
