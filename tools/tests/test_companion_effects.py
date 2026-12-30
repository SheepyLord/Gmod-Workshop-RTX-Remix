"""The page "New effects" of the RTX Remix tab. See test_companion_effects.py.md."""
from pathlib import Path
import re
import subprocess
import unittest

from test_companion import LUAJIT, REPO

LUA = REPO / 'companion/nativeloader/lua'


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class CompanionEffectsTests(unittest.TestCase):
    def run_lua(self, scenario):
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('companion_effects_harness.lua')), str(LUA), scenario],
                                cwd=REPO, capture_output=True, encoding='utf8', errors='replace', timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_every_switch_says_what_it_does_and_opens_its_page(self):
        self.run_lua('page')

    def test_off_and_on_again_as_it_was(self):
        self.run_lua('switches')

    def test_everything_back_to_how_it_came(self):
        self.run_lua('everything')

    def test_the_switches_stand_in_the_order_of_what_they_cost(self):
        """The page says so; the costs stand in the file's own description, in the same order."""
        folder = REPO / 'companion/nativeloader/lua/autorun/client'
        rows = re.findall(r'^    { convar = "(\w+)"', (folder / 'nativeloader_effects.lua').read_text(encoding='utf-8'), re.M)
        table = re.findall(r'^\| [^|]+ \| `(\w+)`[^|]*\|[^|]*\|[^|]*\| (\S[^|]*) \|$', (folder / 'nativeloader_effects.lua.md').read_text(encoding='utf-8'), re.M)
        self.assertEqual(rows, [name for name, _ in table])
        self.assertGreaterEqual(len(rows), 8)

    def test_guests_get_every_file_that_the_page_includes(self):
        page = (LUA / 'autorun/client/nativeloader_effects.lua').read_text(encoding='utf-8')
        sent = (LUA / 'autorun/nativeloader_i18n.lua').read_text(encoding='utf-8')
        included = re.findall(r'include\("nativeloader/(\w+)\.lua"\)', page)
        self.assertEqual(set(included), {'i18n', 'renderer_options'})
        for name in included:
            self.assertTrue(f'"{name}"' in sent or f'nativeloader/{name}.lua' in sent, f'nativeloader/{name}.lua is not sent to clients')

    def test_the_page_in_a_window(self):
        self.run_lua('window')

    def test_a_guest_cannot_change_what_the_host_decides(self):
        self.run_lua('guest')

    def test_without_the_other_add_ons(self):
        self.run_lua('missing')

    def test_the_light_on_smoke(self):
        self.run_lua('smoke')


class BorrowedWordsTests(unittest.TestCase):
    """The page uses the words of the pages it leads to: they must be in those catalogs, in every language."""
    TEXT = (LUA / 'autorun/client/nativeloader_effects.lua').read_text(encoding='utf-8')

    def test_the_water_pages(self):
        words = re.findall(r'\bwater\("((?:[^"\\]|\\.)*)"\)', self.TEXT)
        self.assertGreaterEqual(len(set(words)), 3)
        for po in sorted((REPO / 'companion/i18n/addons').glob('*.po')):
            catalog = po.read_text(encoding='utf-8').replace('\r\n', '\n')
            for text in set(words):
                with self.subTest(language=po.stem, text=text[:40]):
                    self.assertRegex(catalog, 'msgid "' + re.escape(text) + '"\nmsgstr "[^"]')

    def test_the_glass_page(self):
        words = set(re.findall(r'\bglass\("((?:[^"\\]|\\.)*)"\)', self.TEXT))
        self.assertTrue(words)
        for po in sorted((REPO / 'glass/i18n').glob('*.po')):
            catalog = po.read_text(encoding='utf-8').replace('\r\n', '\n')
            for text in words:
                self.assertRegex(catalog, 'msgid "' + re.escape(text) + '"\nmsgstr "[^"]', po.stem)

    def test_the_page_about_fire(self):
        words = set(re.findall(r'\bfluid\("((?:[^"\\]|\\.)*)"\)', self.TEXT))
        self.assertEqual(len(words), 3)
        for po in sorted((REPO / 'fluid/i18n').glob('*.po')):
            catalog = po.read_text(encoding='utf-8').replace('\r\n', '\n')
            for text in words:
                self.assertRegex(catalog, 'msgid "' + re.escape(text) + '"\nmsgstr "[^"]', po.stem)

    def test_the_character_librarys(self):
        keys = set(re.findall(r'\bcharacter\("([^"]+)"\)', self.TEXT))
        self.assertGreaterEqual(len(keys), 8)
        for catalog in sorted((REPO / 'packages/model-hotloader/mmd_hotloader/resource/localization').glob('*/mmdhl.properties')):
            lines = catalog.read_text(encoding='utf-8').splitlines()
            there = {line.split('=', 1)[0] for line in lines if '=' in line and line.split('=', 1)[1].strip()}
            for key in keys:
                with self.subTest(language=catalog.parent.name, key=key):
                    self.assertIn('mmdhl.' + key, there)


if __name__ == '__main__':
    unittest.main()
