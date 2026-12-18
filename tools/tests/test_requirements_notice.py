"""ADR 0335: RTX Remix's minimum specification and GMod's own warnings in an RTX start, and ADR 0425: the Texture detail
raised for an RTX session, and warned about below High (nativeloader/menu/requirements.lua) under LuaJIT. See test_requirements_notice.py.md."""
import os
from pathlib import Path
import re
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
SCRIPT = REPO / 'companion/nativeloader/lua/nativeloader/menu/requirements.lua'
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class RequirementsNoticeTests(unittest.TestCase):
    def run_lua(self, scenario):
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('requirements_harness.lua')), str(REPO), scenario],
                                cwd=REPO, capture_output=True, encoding='utf-8', errors='replace', timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_gmods_eight_rtx_warnings_leave_the_problems_list_and_the_count(self):
        self.run_lua('hidden')

    def test_the_problems_window_gains_an_rtx_remix_tab(self):
        self.run_lua('tab')

    def test_a_computer_that_meets_the_minimum_adds_nothing(self):
        self.run_lua('meets')

    def test_a_computer_below_the_minimum_is_warned_in_the_tab_and_counted(self):
        self.run_lua('below')

    def test_the_specifications_rules_for_each_part(self):
        self.run_lua('rules')

    def test_an_older_client_module_compares_what_the_report_has(self):
        self.run_lua('old_module')

    def test_the_sample_shows_counts_and_keeps_nothing(self):
        self.run_lua('preview')

    def test_the_tab_follows_the_players_language(self):
        self.run_lua('translations')

    def test_texture_detail_below_high_is_warned_in_the_tab_and_counted(self):
        self.run_lua('texture_detail')

    def test_nothing_runs_outside_the_menu(self):
        self.run_lua('outside')

    def test_the_script_compiles(self):
        result = subprocess.run([LUAJIT, '-e', f"assert(loadfile([[{SCRIPT}]]))"],
                                cwd=REPO, capture_output=True, encoding='utf-8', errors='replace', timeout=60)
        self.assertEqual(result.returncode, 0, result.stderr)


class RequirementsAgreeTests(unittest.TestCase):
    """The minimum the card states is the one README.md lists, and the warnings it leaves out are the ones the RTX
    session's settings cause."""

    def test_the_minimum_is_readmes(self):
        readme = (REPO / 'README.md').read_text(encoding='utf-8')
        requirements = readme[readme.index('## Requirements'):readme.index('## Installation')]
        script = SCRIPT.read_text(encoding='utf-8')
        self.assertIn('| **System** | Windows 11, 64-bit |', requirements)
        self.assertIn('N"Windows 11, 64-bit"', script)
        self.assertIn('| **CPU** | Intel Core i5-10600K / AMD Ryzen 5 5600X |', requirements)
        self.assertIn('{ "Intel Core i5-10600K", "AMD Ryzen 5 5600X" }', script)
        self.assertIn('NVIDIA GeForce RTX 3060 8 GB Laptop GPU', requirements)
        self.assertIn('AMD Radeon RX 6700 XT 12 GB', requirements)
        self.assertIn('{ "NVIDIA GeForce RTX 3060 8 GB Laptop GPU", "AMD Radeon RX 6700 XT 12 GB" }', script)
        self.assertRegex(requirements, r'\| \*\*Video memory\*\* \| 8 GB at least')
        self.assertIn('local MIN_VIDEO_GB = 8', script)
        self.assertRegex(requirements, r'\| \*\*System memory\*\* \| 16 GB at least')
        self.assertIn('local MIN_MEMORY_GB = 16', script)

    def test_the_left_out_warnings_are_the_rtx_sessions(self):
        session = (REPO / 'packages/fixes/garrysmod/garrysmod/cfg/autoexec.cfg').read_text(encoding='utf-8')
        for line in ('mat_specular 0', 'mat_bumpmap 0', 'gmod_mcore_test 1'):
            self.assertRegex(session, r'(?m)^' + re.escape(line) + r'\s*$')
        script = SCRIPT.read_text(encoding='utf-8')
        hidden = re.search(r'local HIDDEN = \{(.*?)\}', script, re.S).group(1)
        self.assertEqual(sorted(re.findall(r'"([^"]+)"', hidden)), sorted([
            '#problem.no_ps14', '#problem.no_hdr', '#problem.no_vs20', '#problem.no_ps20', 'mat_dxlevel',
            'mat_specular', 'mat_bumpmap', 'gmod_mcore_test']))

    def test_the_script_is_in_the_render_guards_bundled_list(self):
        guard = (REPO / 'companion/nativeloader/lua/autorun/_nativeloader_guard.lua').read_text(encoding='utf-8')
        self.assertIn('lua/nativeloader/menu/requirements.lua', guard)


if __name__ == '__main__':
    unittest.main()
