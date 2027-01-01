"""Process counters, frame and tick timing, and cleanup for the isolated QA fixture."""
import importlib.util
import os
from pathlib import Path
import shutil
import subprocess
import unittest
from unittest import mock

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


    def sample(self, seconds, interval, gpu=(), exits_after=99):
        """process_rows with a clock that only sleep moves. gpu: what each query of the GPU counter gives, or raises."""
        clock, asked, answers = [100.], [0], iter(gpu)

        def times(_, creation, exit_time, kernel, user):
            # Windows leaves the exit time of a running process undefined.
            creation._obj.value, exit_time._obj.value = 1, 0xCCCCCCCC
            kernel._obj.value, user._obj.value = 10**7, 2 * 10**7
            return 1

        def exit_code(_, code):
            asked[0] += 1
            code._obj.value = 259 if asked[0] <= exits_after else 0
            return 1
        calls = {'OpenProcess': lambda *_: 1, 'CloseHandle': lambda _: 1, 'K32GetProcessMemoryInfo': lambda *_: 1,
                 'GetProcessTimes': times, 'GetExitCodeProcess': exit_code}

        class Counters:
            def rows(self):
                answer = next(answers)
                if isinstance(answer, Exception):
                    raise answer
                return answer

            def close(self):
                pass
        moving = mock.Mock(time=lambda: 0., perf_counter=lambda: clock[0],
                           sleep=lambda wait: clock.__setitem__(0, clock[0] + wait))
        with mock.patch.object(perf.C, 'WinDLL', create=True), mock.patch.object(perf, 'time', moving), \
                mock.patch.object(perf, 'bind', lambda dll, name, *_: calls[name]), mock.patch.object(perf, 'GpuCounters', Counters):
            return list(perf.process_rows(21, seconds, interval))

    def test_the_window_ends_on_time_and_a_running_process_has_no_exit_time(self):
        rows = self.sample(.5, .3, gpu=[[]] * 4)
        self.assertEqual([round(r['elapsed'], 6) for r in rows], [0, .3, .5])
        self.assertEqual([r['cpu'] for r in rows], [3.] * 3)

    def test_an_exited_process_ends_the_sample(self):
        with self.assertRaisesRegex(OSError, 'exited'):
            self.sample(.5, .25, gpu=[[]] * 4, exits_after=1)

    def test_a_gpu_error_belongs_to_its_own_sample(self):
        rows = self.sample(.75, .25, gpu=[OSError('PDH 0x800007d5'), [('pid_21_luid_a', 7, 0)], [], [('pid_21_luid_a', 9, 0)]])
        self.assertEqual([(r['dedicated'], r.get('gpuError')) for r in rows],
                         [(None, 'PDH 0x800007d5'), (7, None), (None, 'no valid process instance'), (9, None)])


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
