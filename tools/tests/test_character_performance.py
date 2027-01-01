"""Process counters, frame and tick timing, and cleanup for the isolated QA fixture."""
import importlib.util
import os
from pathlib import Path
import shutil
import subprocess
import unittest

TOOLS = Path(__file__).resolve().parents[1]
QA = TOOLS / 'qa'
LUAJIT = shutil.which('luajit') or Path(os.getenv('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
spec = importlib.util.spec_from_file_location('character_perf', QA / 'character_perf.py')
perf = importlib.util.module_from_spec(spec)
spec.loader.exec_module(perf)


class ProcessTests(unittest.TestCase):
    def test_dedicated_memory_is_only_this_process_across_adapters(self):
        rows = [('pid_21_luid_a_phys_0', 100, 0), ('pid_21_luid_b_phys_1', 200, 1),
                ('pid_211_luid_a_phys_0', 300, 0), ('_Total', 600, 0)]
        self.assertEqual(perf.dedicated_bytes(rows, 21), 300)
        self.assertEqual(perf.dedicated_bytes(rows, 211), 300)
        self.assertIsNone(perf.dedicated_bytes(rows, 2))
        self.assertIsNone(perf.dedicated_bytes(rows + [('pid_21_luid_c', 0, 3)], 21))
        self.assertEqual(perf.dedicated_bytes([('pid_21_luid_a', 0, 0)], 21), 0)

    def test_gpu_occupancy_takes_the_busiest_engine_only_for_this_process(self):
        rows = [('pid_21_a_engtype_Copy', 4, 0), ('pid_21_a_engtype_3D', 81.5, 1),
                ('pid_21_b_engtype_3D', 35, 1), ('pid_211_a_engtype_3D', 96, 0),
                ('pid_21_b_engtype_Compute', 100, 2)]
        self.assertEqual(perf.gpu_busy(rows, 21), (81.5, '3D'))
        self.assertEqual(perf.gpu_busy(rows, 2), (None, None))

    def test_process_cpu_counts_occupied_cores_and_distinguishes_missing_vram(self):
        rows = [{'elapsed': i, 'cpu': 3*i, 'private': (i+1)*perf.MIB, 'workingSet': 2*perf.MIB,
                 'dedicated': None} for i in range(3)]
        report = perf.summarize(rows)
        self.assertEqual(report['private']['median'], 2)
        self.assertEqual(report['private']['peak'], 3)
        self.assertEqual(report['cpuCores'], 3)
        self.assertNotIn('dedicated', report)
        self.assertNotIn('cpuCores', perf.summarize(rows[:1]))

    @unittest.skipUnless(os.name=='nt', 'Windows process counters')
    def test_query_own_process_without_a_gpu_context(self):
        rows = list(perf.process_rows(os.getpid(), .5, .25, engines=True))
        self.assertGreaterEqual(len(rows), 2)
        self.assertGreater(rows[0]['workingSet'], 0)
        self.assertGreater(rows[0]['private'], 0)
        self.assertGreaterEqual(rows[-1]['cpu'], rows[0]['cpu'])


@unittest.skipUnless(Path(LUAJIT).is_file(), 'LuaJIT is not installed')
class ProbeTests(unittest.TestCase):
    def test_both_realms_with_synthetic_clocks(self):
        self.run_realms('character_performance_harness.lua', 'character_perf.lua')

    def test_fixture_spawn_input_failure_and_cleanup(self):
        self.run_realms('character_performance_scene.lua', 'character_perf_scene.lua')

    def run_realms(self, fixture, probe):
        harness = Path(__file__).with_name(fixture)
        for realm in ('server', 'client'):
            with self.subTest(realm=realm):
                run = subprocess.run([LUAJIT, harness, QA/probe, realm], capture_output=True,
                                     encoding='utf-8', errors='replace', timeout=15)
                self.assertEqual(run.returncode, 0, run.stdout+run.stderr)
                self.assertIn('PASS '+realm, run.stdout)

    def test_scene_compiles_and_refuses_other_maps(self):
        check = ('local f=assert(loadfile("tools/qa/character_perf_scene.lua")) '
                 'game={SinglePlayer=function()return true end,GetMap=function()return "other" end} '
                 'local ok,why=pcall(f) assert(not ok and tostring(why):find("gm_construct"))')
        subprocess.run([LUAJIT, '-e', check], cwd=TOOLS.parent, check=True, timeout=15)
