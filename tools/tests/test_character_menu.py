"""Character context menu, state selection, permission checks and diagnostics."""
import os
from pathlib import Path
import re
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]
ADDON = ROOT / 'packages' / 'model-hotloader' / 'mmd_hotloader'
MODULES = ADDON / 'lua' / 'mmdhl'
HARNESS = Path(__file__).with_name('character_menu.lua')
LUAJIT = shutil.which('luajit')
if not LUAJIT:
    exe = Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
    if exe.is_file():
        LUAJIT = str(exe)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class CharacterMenuTests(unittest.TestCase):
    def run_case(self, case):
        result = subprocess.run([LUAJIT, HARNESS.as_posix(), MODULES.as_posix(), case],
                                text=True, encoding='utf-8', errors='replace', capture_output=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + case, result.stdout)

    def test_only_supported_characters_get_one_menu(self):
        self.run_case('tree')

    def test_state_choices_and_independent_controller_switches(self):
        self.run_case('states')

    def test_only_post_activation_spawns_can_start_the_controller(self):
        self.run_case('activation')

    def test_behaviour_rechecks_the_original_character_even_for_local_choices(self):
        self.run_case('behaviour')

    def test_accepted_state_is_checked_until_server_confirmation(self):
        self.run_case('selection')

    def test_controller_transport_revalidates_generation_owner_and_permission(self):
        self.run_case('transport')

    def test_joint_report_never_retargets_or_writes_the_clipboard(self):
        self.run_case('diagnostics')

    def test_seven_languages_scroll_and_keep_long_voices_available(self):
        self.run_case('layout')

    def test_host_and_guest_head_hit_controls_in_both_pages(self):
        self.run_case('settings')


class CharacterCatalogTests(unittest.TestCase):
    def test_localized_paths_and_fields(self):
        root = ADDON / 'resource' / 'localization'
        code = (MODULES / 'life_ui.lua').read_text(encoding='utf-8')
        keys = set(re.findall(r"L\(?'((?:life\.(?:menu|state|head_faint)|active\.property)[a-z0-9_.]*)'", code))
        self.assertGreater(len(keys), 45)
        expected = {}
        for lang in ('en', 'fr', 'ja', 'ko', 'ru', 'zh-cn', 'zh-tw'):
            phrases = {}
            for line in (root / lang / 'mmdhl.properties').read_text(encoding='utf-8-sig').splitlines():
                key, _, value = line.partition('=')
                key = key.removeprefix('mmdhl.')
                if key not in keys:
                    continue
                self.assertNotIn(key, phrases, f'{lang} duplicate {key}')
                self.assertTrue(value.strip(), f'{lang} empty {key}')
                fields = sorted(re.findall(r'\{\w+\}', value))
                self.assertEqual(fields, expected.setdefault(key, fields), f'{lang} fields {key}')
                phrases[key] = value
            self.assertEqual(set(phrases), keys, lang)
            for path, group, action in (('wake_first', 'state', 'life.menu.wake'),
                                        ('revive_first', 'physics', 'life.menu.alive'),
                                        ('release_first', 'physics', 'active.property.rest')):
                self.assertIn(phrases['life.menu.' + group] + ' > ' + phrases[action],
                              phrases['life.menu.' + path], lang)


if __name__ == '__main__':
    unittest.main()
