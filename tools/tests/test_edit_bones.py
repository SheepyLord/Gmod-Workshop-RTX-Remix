"""ADR 0383: Edit Bones says why it could not start (the companion's nativeloader_edit_bones.lua, run under LuaJIT by
edit_bones_harness.lua, once per scenario), and its English text is in every catalog."""
import os
from pathlib import Path
import re
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
SCRIPT = REPO / 'companion/nativeloader/lua/autorun/server/nativeloader_edit_bones.lua'
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


class EditBonesSourceTests(unittest.TestCase):
    def test_the_render_guard_lists_it_as_the_packages_own(self):
        guard = (REPO / 'companion/nativeloader/lua/autorun/_nativeloader_guard.lua').read_text(encoding='utf-8')
        self.assertIn('lua/autorun/server/nativeloader_edit_bones.lua', guard.splitlines())

    def test_server_only_and_rtx_starts_only(self):
        text = SCRIPT.read_text(encoding='utf-8')
        self.assertIn('if not SERVER or MENU_DLL then return end', text)
        self.assertIn('if NativeLoaderRTXStart and not NativeLoaderRTXStart() then return end', text)

    def test_every_line_is_translated(self):
        text = SCRIPT.read_text(encoding='utf-8')
        lines = re.findall(r'\bN"((?:[^"\\\n]|\\.)*)"', text)
        self.assertEqual(len(lines), 3)
        for po in sorted((REPO / 'companion/i18n').glob('*.po')):
            catalog = po.read_text(encoding='utf-8')
            for line in lines:
                match = re.search(r'msgid "' + re.escape(line) + r'"\nmsgstr "((?:[^"\\\n]|\\.)*)"', catalog)
                self.assertIsNotNone(match, f'{po.name}: {line}')
                self.assertNotEqual(match.group(1), '', f'{po.name} leaves it untranslated: {line}')
                self.assertEqual(re.findall(r'%[ds]', match.group(1)), re.findall(r'%[ds]', line), f'{po.name}: {line}')


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class EditBonesTests(unittest.TestCase):
    def run_case(self, scenario):
        done = subprocess.run([LUAJIT, str(Path(__file__).with_name('edit_bones_harness.lua')), str(REPO), scenario],
                              capture_output=True, text=True, timeout=20)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertIn('PASS ' + scenario, done.stdout)

    def test_nothing_is_said_when_edit_bones_starts(self):
        self.run_case('success')

    def test_a_full_game_names_its_count_and_classes(self):
        self.run_case('full')

    def test_an_unknown_widget_class(self):
        self.run_case('unknown-class')

    def test_another_refusal_gives_the_count(self):
        self.run_case('other')

    def test_nobody_is_told_outside_a_request(self):
        self.run_case('nobody-asked')

    def test_an_error_of_edit_bones_is_raised_again(self):
        self.run_case('receive-error')

    def test_installed_at_init_post_entity_when_loaded_late(self):
        self.run_case('late')

    def test_the_hosts_language(self):
        self.run_case('translated')

    def test_a_line_fits_the_chat(self):
        self.run_case('long')

    def test_nothing_in_a_start_without_rtx(self):
        self.run_case('no-rtx')


if __name__ == '__main__':
    unittest.main()
