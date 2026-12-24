"""GitHub issue 26 (ADR 0373): a translated Model Hotloader name keeps the name the model or its package came with
beside it, wherever the name stands for the model. See test_hotloader_names.py.md."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
ROOT = REPO / 'packages/model-hotloader/mmd_hotloader'
LUA = ROOT / 'lua'
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class NamesTests(unittest.TestCase):
    def run_lua(self, scenario):
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('hotloader_names_harness.lua')), str(ROOT),
                                 scenario], cwd=REPO, capture_output=True, encoding='utf8', errors='replace',
                                timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_a_translated_name_keeps_its_original_beside_it(self):
        self.run_lua('label')

    def test_a_name_without_translation_shows_alone(self):
        self.run_lua('untranslated')

    def test_an_english_reader_sees_the_name_alone(self):
        self.run_lua('english')

    def test_english_terms_are_read_only_when_their_name_can_be_shown(self):
        self.run_lua('terms')

    def test_a_renamed_model_keeps_the_typed_name(self):
        self.run_lua('renamed')


class NamesSourceTests(unittest.TestCase):
    """Where a library entry's name stands for the model, the label with the original is shown."""

    def read(self, path):
        return (LUA / path).read_text(encoding='utf8')

    def test_the_library_rows_and_header_use_the_label(self):
        ui = self.read('mmdhl/ui.lua')
        shown = ui[ui.index('local function shownName('):]
        shown = shown[:shown.index('\n')]
        self.assertIn('EntryLabel', shown)

    def test_editor_titles_and_tool_lists_use_the_label(self):
        for path in ('mmdhl/bodygroups.lua', 'mmdhl/entity_editor.lua', 'mmdhl/physics_editor_ui.lua',
                     'mmdhl/props/editor.lua', 'mmdhl/workshop_export.lua',
                     'weapons/gmod_tool/stools/mmdhl_prop.lua'):
            with self.subTest(path=path):
                text = self.read(path)
                self.assertIn('names.EntryLabel(', text)
                self.assertNotIn('names.EntryName(', text)

    def test_the_npc_list_and_spawn_icons_show_both(self):
        actors = self.read('mmdhl/actors.lua')
        self.assertIn('mmdhl.names.Both(rig.name,rig.asset)', actors)
        self.assertIn('name=mmdhl.names.Both(name,rig.asset)', actors)
        self.assertNotIn('names.Display(', actors)

    def test_every_catalog_formats_both_names(self):
        for catalog in sorted((ROOT / 'resource/localization').glob('*/mmdhl.properties')):
            with self.subTest(language=catalog.parent.name):
                lines = [line for line in catalog.read_text(encoding='utf8').splitlines()
                         if line.startswith('mmdhl.names.both=')]
                self.assertEqual(len(lines), 1)
                self.assertIn('{translation}', lines[0])
                self.assertIn('{original}', lines[0])


if __name__ == '__main__':
    unittest.main()
