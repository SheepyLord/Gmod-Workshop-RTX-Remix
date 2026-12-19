"""ADR 0427: which sequence the Character Motion Importer builds and plays a model from (sh_core.lua's reference
lookup), stock Half-Life 2 models included, under LuaJIT. See test_motion_reference.py.md."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
ADDON = REPO / 'packages/character-motion-importer/mmd_vmd_npc/lua/mmd_vmd_npc'
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class MotionReferenceTests(unittest.TestCase):
    def run_lua(self, scenario):
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('motion_reference_harness.lua')), scenario, str(ADDON)],
                                cwd=REPO, capture_output=True, encoding='utf-8', errors='replace', timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_a_port_with_the_standard_reference_is_unchanged(self):
        self.run_lua('mmd_port')

    def test_citizens_build_from_their_reference_with_the_arms_raised(self):
        # The user's request of 2026-12-19: stock HL2 models dance too. Citizens were refused for want of a Referencef.
        self.run_lua('citizen')

    def test_a_referencef_still_comes_first(self):
        self.run_lua('referencef')

    def test_hl2_npcs_build_from_their_ragdoll_sequence(self):
        # Alyx, Barney: no Reference, and an idlenoise that is a delta layer, not a turned basis.
        self.run_lua('hl2_npc')

    def test_combine_soldiers_build_from_their_ragdoll_sequence(self):
        self.run_lua('combine')

    def test_an_idlenoise_basis_is_kept(self):
        self.run_lua('idlenoise_basis')

    def test_a_model_with_no_pose_is_refused(self):
        self.run_lua('no_pose')


if __name__ == '__main__':
    unittest.main()
