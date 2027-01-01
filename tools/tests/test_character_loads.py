"""Exercise the Lua load sampler, plain joint attempts and driven hand ownership."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]
LUA = ROOT / 'packages/model-hotloader/mmd_hotloader/lua/mmdhl'
HERE = Path(__file__).resolve().parent
LOCAL = Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
LUAJIT = shutil.which('luajit') or (str(LOCAL) if LOCAL.is_file() else None)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class CharacterLoads(unittest.TestCase):
    def test_faint_and_handoff_recheck_actual_pressure(self):
        for actor, scenario, modes, dispatch in (
            ('life', 'loaded_faint', ('active', 'parked', 'late', 'capacity'), 'STUB=arg[3]'),
            ('life', 'loaded_passive', ('near',), 'STUB=arg[3]'),
            ('active', 'loaded_resume', ('active', 'parked', 'removed'), 'local run=scenarios[scenario]'),
        ):
            harness = (HERE / f'hotloader_{actor}_harness.lua').read_text(encoding='utf-8')
            state = (HERE / f'character_state_{actor}.lua').read_text(encoding='utf-8')
            loads = (HERE / f'character_loads_{actor}.lua').read_text(encoding='utf-8')
            self.assertEqual(harness.count(dispatch), 1)
            program = harness.replace(dispatch, '\n'.join((state, loads, dispatch)))
            for mode in modes:
                with self.subTest(actor=actor, mode=mode):
                    result = subprocess.run(
                        [LUAJIT, '-', scenario, LUA.as_posix(), (HERE / 'hotloader_life_stub.lua').as_posix(), mode],
                        input=program, cwd=ROOT, text=True, encoding='utf-8', errors='replace',
                        capture_output=True, timeout=30)
                    self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                    self.assertIn('PASS ' + scenario, result.stdout)

    def test_sustained_loads_and_single_owner_braces(self):
        result = subprocess.run(
            [LUAJIT, str(HERE / 'character_loads.lua'), 'fixture', str(LUA),
             str(HERE / 'hotloader_active_harness.lua')],
            cwd=ROOT, capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        for scenario in ('loads', 'sleepers', 'welds', 'points', 'pairs', 'driven'):
            with self.subTest(scenario=scenario):
                self.assertIn('PASS ' + scenario, result.stdout)


if __name__ == '__main__':
    unittest.main()
