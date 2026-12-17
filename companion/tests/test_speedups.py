"""Run the companion's spawn icon pacing, LuaJIT limits and SQLite WAL files under LuaJIT (ADRs 0403-0405)."""
from pathlib import Path
import subprocess
import unittest
from test_mmd_alpha import LUAJIT, ROOT

AUTORUN = ROOT / 'companion/nativeloader/lua/autorun'
CASES = (
    ('client/nativeloader_spawnicons.lua', ('icons', 'icons_off', 'icons_error', 'rtx_off')),
    ('client/nativeloader_luajit.lua', ('jit', 'jit_missing', 'rtx_off')),
    ('server/nativeloader_luajit.lua', ('jit_server', 'rtx_off')),
    ('client/nativeloader_sqlite.lua', ('sql', 'sql_already', 'rtx_off')),
    ('server/nativeloader_sqlite.lua', ('sql_server', 'rtx_off')),
)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class SpeedupTests(unittest.TestCase):
    def test_scenarios(self):
        for file, scenarios in CASES:
            for scenario in scenarios:
                with self.subTest(file=file, scenario=scenario):
                    result = subprocess.run([LUAJIT, str(Path(__file__).with_name('speedups_harness.lua')),
                                             str(AUTORUN / file), scenario], capture_output=True, text=True, timeout=30)
                    self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                    self.assertIn('PASS ' + scenario, result.stdout)


if __name__ == '__main__':
    unittest.main()
