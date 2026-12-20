"""GitHub issue 47 (ADR 0438): a Model Hotloader player model's parts. Runs hotloader_player_parts_harness.lua under
LuaJIT. See test_hotloader_player_parts.py.md."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

REPO = Path(__file__).resolve().parents[2]
LUA = REPO / 'packages/model-hotloader/mmd_hotloader/lua/mmdhl'
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


def between(text: str, start: str, end: str) -> str:
    """The production code from `start` up to (not including) `end`."""
    first = text.index(start)
    return text[first:text.index(end, first)]


def slices(folder: Path) -> str:
    """The library panel's Place, which the harness cannot load from ui.lua: that file uses Garry's Mod's `continue`."""
    ui = (folder / 'ui.lua').read_text(encoding='utf8')
    return '-- slice place\n' + between(ui, 'function PANEL:Place(role)', 'function PANEL:PlaceProp()') + '-- end place\n'


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class PlayerPartsTests(unittest.TestCase):
    def run_lua(self, scenario):
        scratch = REPO / 'out/tmp'
        scratch.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix='hl-parts-', dir=scratch) as folder:
            selected = Path(folder) / 'slices.lua'
            selected.write_bytes(slices(LUA).encode('utf8'))
            result = subprocess.run([LUAJIT, str(Path(__file__).with_name('hotloader_player_parts_harness.lua')), scenario,
                                     str(LUA), str(selected)], cwd=REPO, capture_output=True, encoding='utf8',
                                    errors='replace', timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_the_preset_comes_back_after_the_gamemode_or_a_selector_sets_the_parts(self):
        self.run_lua('sweep')

    def test_the_clients_answer_is_paced_bounded_and_for_its_own_model(self):
        self.run_lua('pace')

    def test_the_client_answers_with_the_chosen_preset_else_the_default(self):
        self.run_lua('client')

    def test_use_as_player_model_keeps_the_panels_preset(self):
        self.run_lua('panel')


if __name__ == '__main__':
    unittest.main()
