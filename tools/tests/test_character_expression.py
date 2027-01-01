"""Check Life's regional release, gesture choices and alternate facial writer."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]
LUA = ROOT / 'packages/model-hotloader/mmd_hotloader/lua/mmdhl'
TESTS = ROOT / 'tools/tests'
LOCAL = Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
LUAJIT = shutil.which('luajit') or (str(LOCAL) if LOCAL.is_file() else None)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class CharacterExpressionTests(unittest.TestCase):
    def run_case(self, name, *, active=False):
        harness = 'active' if active else 'life'
        extension = 'character_expression' + ('_active' if active else '')
        data = (TESTS / f'hotloader_{harness}_harness.lua').read_text(encoding='utf-8')
        extra = (TESTS / f'{extension}.lua').read_text(encoding='utf-8')
        marker = 'local run=scenarios[scenario]' if active else 'STUB=arg[3]'
        self.assertEqual(data.count(marker), 1)
        args = [LUAJIT, '-', 'expression_' + name, LUA.as_posix()]
        if not active:
            args.append((TESTS / 'hotloader_life_stub.lua').as_posix())
        p = subprocess.run(args, cwd=ROOT, input=data.replace(marker, extra + '\n' + marker),
                           capture_output=True, text=True, encoding='utf-8', errors='replace', timeout=30)
        self.assertEqual(p.returncode, 0, p.stdout + p.stderr)
        self.assertIn('PASS expression_' + name, p.stdout)

    def test_measured_knee_and_arm_release(self):
        self.run_case('release')

    def test_loaded_chain_yields_and_cannot_replay_after_thaw(self):
        self.run_case('load')

    def test_gravity_and_the_support_choose_the_endpoint(self):
        self.run_case('gravity')

    def test_grip_retires_the_selected_chain_only(self):
        self.run_case('grip')

    def test_motor_expires_without_a_physics_callback(self):
        self.run_case('pending')

    def test_gesture_history_filters_by_available_side_and_state(self):
        self.run_case('memory')

    def test_tempo_and_face_vary_without_consuming_gameplay_draws(self):
        self.run_case('individual')

    def test_slow_and_interrupted_schedules_discard_expired_work(self):
        self.run_case('quiet')

    def test_legacy_face_respects_style_and_the_snapshot(self):
        self.run_case('fallback', active=True)

    def test_controller_disengages_a_caught_limb_and_hands_off(self):
        self.run_case('ownership', active=True)


if __name__ == '__main__':
    unittest.main()
