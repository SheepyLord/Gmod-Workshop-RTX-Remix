"""GitHub issues 27 and 29 (ADR 0375): tool overlays in the world under RTX. See test_tool_overlays.py.md."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
OVERLAYS = REPO / 'companion/nativeloader/lua/autorun/client/nativeloader_tool_overlays.lua'
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class ToolOverlaysTests(unittest.TestCase):
    def run_lua(self, scenario):
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('tool_overlays_harness.lua')), str(OVERLAYS),
                                 scenario], cwd=REPO, capture_output=True, encoding='utf8', errors='replace', timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_gmods_widgets_draw_after_the_hud_once_a_frame(self):
        # Edit Bones' arrows vanished in the path-traced scene (PoC runs 02-06).
        self.run_lua('widgets')

    def test_with_the_hud_hidden_the_widgets_stay_where_gmod_puts_them(self):
        self.run_lua('hidden_hud')

    def test_the_widgets_draw_from_the_main_view(self):
        # After the HUD EyeAngles() answered another view: the overlay was 14 degrees of pitch off (PoC run 04).
        self.run_lua('main_view')

    def test_the_pass_is_let_go_with_the_last_widget(self):
        self.run_lua('released')

    def test_ragdoll_movers_discs_use_its_plain_drawing_for_the_session(self):
        self.run_lua('discs')

    def test_nothing_changes_without_rtx(self):
        self.run_lua('not_rtx')


class ToolOverlaysPackagingTests(unittest.TestCase):
    def test_the_render_guard_knows_the_file(self):
        guard = (REPO / 'companion/nativeloader/lua/autorun/_nativeloader_guard.lua').read_text(encoding='utf8')
        self.assertIn('\nlua/autorun/client/nativeloader_tool_overlays.lua\n', guard)


if __name__ == '__main__':
    unittest.main()
