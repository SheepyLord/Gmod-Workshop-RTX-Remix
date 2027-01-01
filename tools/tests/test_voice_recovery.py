"""Run the production Life/voice/adapter integration cases with two mocked engine realms."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest


ROOT = Path(__file__).resolve().parents[2]
WRITER = ROOT / 'packages/model-hotloader/mmd_hotloader/lua/mmdhl'
SOUNDS = ROOT / 'packages/sounds/nlsounds/lua/nlsounds'
HARNESS = Path(__file__).with_name('voice_recovery.lua')
LUAJIT = shutil.which('luajit') or str(Path(os.getenv('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe')


@unittest.skipUnless(Path(LUAJIT).is_file(), 'LuaJIT unavailable')
class VoiceRecoveryTests(unittest.TestCase):
    def run_cases(self, *cases):
        for case in cases:
            with self.subTest(case=case):
                result = subprocess.run(
                    [LUAJIT, str(HARNESS), case, WRITER.as_posix(), SOUNDS.as_posix()],
                    capture_output=True, text=True, encoding='utf-8', errors='replace', timeout=60,
                )
                self.assertEqual(result.returncode, 0, result.stdout[-2000:] + result.stderr)
                self.assertIn(f'PASS {case} ', result.stdout)

    def test_live_chat_returns_with_its_actor(self):
        harness = HARNESS.with_name('hotloader_life_harness.lua')
        stub = HARNESS.with_name('hotloader_life_stub.lua')
        result = subprocess.run(
            [LUAJIT, str(harness), 'voice_chat_reentry', WRITER.as_posix(), stub.as_posix()],
            capture_output=True, text=True, encoding='utf-8', errors='replace', timeout=60,
        )
        self.assertEqual(result.returncode, 0, result.stdout[-2000:] + result.stderr)
        self.assertIn('PASS voice_chat_reentry', result.stdout)

    def test_stock_voice_and_ownership(self):
        self.run_cases('stock', 'replacement', 'transit', 'unassigned', 'old_banks', 'selection', 'lip_failures', 'lost_patch', 'audible_breath')

    def test_the_visible_body_has_the_voice_and_ends_with_it(self):
        self.run_cases('visible_body', 'handover', 'solo_sleeper')

    def test_priorities_timing_and_cooldowns(self):
        self.run_cases('duration', 'priority', 'resize', 'repeat', 'cadence', 'live_rates', 'interruption', 'aliases')

    def test_nonverbal_levels_rotation_and_exertion(self):
        self.run_cases('mix', 'nonverbal', 'winded')

    def test_state_and_airway_interruptions(self):
        self.run_cases('airway', 'reclaim', 'breach')


if __name__ == '__main__':
    unittest.main()
