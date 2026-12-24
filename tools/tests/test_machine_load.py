"""tools/lib/machine_load.py: whether other programs kept the machine busy, and what a crash is worth then. Windows' own
numbers are replaced, except in one test that only asks whether they arrive."""
import contextlib
import io
import json
import sys
import time
import unittest
from pathlib import Path
from unittest import mock

if sys.platform != 'win32':
    raise unittest.SkipTest('machine_load.py reads Windows counters')

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'lib'))
import machine_load as ml  # noqa: E402


def sample(gpu=3.0, cpu=5.0, ram=20000, commit=30000, games=(), programs=()):
    return {'utc': '2026-12-23T10:00:00Z', 'gpu_others_pct': gpu, 'cpu_others_pct': cpu, 'ram_free_mib': ram,
            'commit_free_mib': commit, 'other_games': list(games),
            'programs': [{'name': n, 'gpu_pct': g, 'cpu_pct': c} for n, g, c in programs]}


GAME = sample(gpu=90, games=['gmod_win64.exe'], programs=[('gmod_win64.exe', 90, 9)])


class Reasons(unittest.TestCase):
    def test_a_quiet_machine_has_none(self):
        self.assertEqual(ml.reasons(sample(programs=[('chat.exe', 6, 2)])), [])

    def test_a_second_game_counts_even_when_it_rests_and_is_named_once(self):
        self.assertEqual(ml.reasons(sample(games=['gmod.exe'])), ['another game is open: gmod.exe'])
        self.assertEqual(ml.reasons(GAME), ['another game is open: gmod_win64.exe'])

    def test_one_program_or_many_on_the_graphics_card(self):
        self.assertEqual(ml.reasons(sample(gpu=41, programs=[('duck.exe', 38, 4)])),
                         ['duck.exe uses 38 % of the graphics card'])
        self.assertEqual(ml.reasons(sample(gpu=24, programs=[('a.exe', 8, 0), ('b.exe', 8, 0), ('c.exe', 8, 0)])),
                         ['other programs together use 24 % of the graphics card'])
        # The desktop draws for the test game's own window.
        self.assertEqual(ml.reasons(sample(programs=[('dwm.exe', 30, 1)])), [])

    def test_processor_and_memory(self):
        self.assertEqual(ml.reasons(sample(cpu=55)), ['other programs use 55 % of the processor'])
        self.assertEqual(ml.reasons(sample(ram=900, commit=2000)),
                         ['only 900 MiB of memory are free', 'only 2000 MiB of memory can still be promised'])

    def test_an_unmeasured_graphics_card_is_no_reason_by_itself(self):
        self.assertEqual(ml.reasons(sample(gpu=None)), [])


class Reports(unittest.TestCase):
    def test_nothing_measured(self):
        record = ml.report([])
        self.assertIsNone(record['quiet'])
        self.assertIn('nobody measured', ml.crash_evidence(record))
        self.assertIn('nobody measured', ml.crash_evidence(None))

    def test_the_minute_before_a_failure_decides(self):
        # Busy at the start only: the crash two minutes later counts.
        early = [(0, GAME)] + [(t, sample()) for t in range(5, 130, 5)]
        record = ml.report(early, failed_at=125)
        self.assertTrue(record['quiet'])
        self.assertEqual(record['busy_samples'], 1)
        self.assertEqual(ml.crash_evidence(record), 'the machine was quiet')
        # Busy half a minute before: it does not, however quiet it was at the end.
        late = [(t, GAME if t == 95 else sample()) for t in range(0, 130, 5)]
        record = ml.report(late, failed_at=125)
        self.assertFalse(record['quiet'])
        self.assertEqual(ml.crash_evidence(record), 'inconclusive: the machine was busy (another game is open: gmod_win64.exe)')
        self.assertEqual(record['at_failure'], sample())
        # What came after the failure says nothing about it.
        after = [(t, GAME if t > 60 else sample()) for t in range(0, 100, 5)]
        self.assertTrue(ml.report(after, failed_at=60)['quiet'])
        # A game that fails before the first sample is judged by the first one after it.
        self.assertFalse(ml.report([(3, GAME)], failed_at=1)['quiet'])

    def test_each_reason_once_with_its_worst_number(self):
        record = ml.report([(0, sample(cpu=40, ram=3000)), (5, sample(cpu=90, ram=800)), (10, sample(cpu=35, ram=2000))])
        self.assertEqual(record['why'], ['other programs use 90 % of the processor', 'only 800 MiB of memory are free'])

    def test_the_programs_are_listed_with_their_peaks(self):
        record = ml.report([(0, sample(programs=[('a.exe', 4, 1), ('b.exe', 1, 9)])), (5, sample(programs=[('a.exe', 7, 3)]))])
        self.assertEqual(record['programs'], [{'name': 'b.exe', 'gpu_pct': 1, 'cpu_pct': 9}, {'name': 'a.exe', 'gpu_pct': 7, 'cpu_pct': 3}])

    def test_a_card_nobody_could_measure_makes_a_crash_inconclusive(self):
        record = ml.report([(0, sample(gpu=None))], failed_at=1)
        self.assertIn('could not be measured', ml.crash_evidence(record))


class Sampling(unittest.TestCase):
    ENTRIES = {4: (0, 'System'), 10: (1, 'python.exe'), 11: (10, 'gmod_win64.exe'), 12: (11, 'helper.exe'),
               20: (1, 'gmod_win64.exe'), 21: (1, 'chat.exe'), 22: (1, 'chat.exe')}

    def test_our_own_processes_and_what_they_started_do_not_count(self):
        self.assertEqual(ml.family(self.ENTRIES, [10]), {10, 11, 12})
        self.assertEqual(ml.family(self.ENTRIES, [99]), set())

    def test_a_sample_is_what_happened_since_the_last(self):
        times = iter([{10: 0, 11: 100, 20: 50, 21: 0, 22: 0}, {10: 10, 11: 300, 20: 150, 21: 30, 22: 20}])
        clock = iter([(1000, 2000), (1400, 3000)])  # idle, total: 1000 passed, 600 of them busy
        gpu = mock.Mock()
        gpu.read.return_value = {11: 95.0, 20: 40.0, 21: 2.0}
        with mock.patch.object(ml, 'process_entries', return_value=self.ENTRIES), \
                mock.patch.object(ml, 'process_times', side_effect=lambda pids: next(times)), \
                mock.patch.object(ml, 'system_times', side_effect=lambda: next(clock)), \
                mock.patch.object(ml, 'free_memory', return_value=(9000, 12000)), \
                mock.patch.object(ml, 'GpuCounter', return_value=gpu):
            got = ml.Meter(roots=[10]).sample()
        self.assertEqual(got['cpu_others_pct'], 39.0)  # 600 busy, 210 of them ours
        self.assertEqual(got['gpu_others_pct'], 42.0)
        self.assertEqual(got['other_games'], ['gmod_win64.exe'])  # the user's, not the one we started
        self.assertEqual(got['programs'], [{'name': 'gmod_win64.exe', 'gpu_pct': 40.0, 'cpu_pct': 10.0},
                                           {'name': 'chat.exe', 'gpu_pct': 2.0, 'cpu_pct': 5.0}])
        self.assertEqual((got['ram_free_mib'], got['commit_free_mib']), (9000, 12000))

    def test_windows_answers(self):
        meter = ml.Meter()
        time.sleep(.2)
        got = meter.sample()
        self.assertTrue(0 <= got['cpu_others_pct'] <= 100, got['cpu_others_pct'])
        self.assertGreater(got['ram_free_mib'], 0)
        self.assertTrue(got['gpu_others_pct'] is None or got['gpu_others_pct'] >= 0)
        json.dumps(got)


class Watching(unittest.TestCase):
    def test_a_watch_gathers_and_remembers_the_first_failure(self):
        enough, ticks = ml.threading.Event(), iter(range(1, 1000))

        class Meter:
            count = 0

            def sample(self):
                Meter.count += 1
                if Meter.count >= 3:
                    enough.set()
                return sample()
        watch = ml.Watch(interval=.001, meter=Meter, clock=lambda: next(ticks)).start()
        self.assertTrue(enough.wait(10))
        watch.failed()
        first = watch.failed_at
        watch.failed()
        self.assertEqual(watch.failed_at, first)
        record = watch.close()
        self.assertGreaterEqual(record['samples'], 3)
        self.assertTrue(record['quiet'])
        self.assertFalse(watch.thread.is_alive())

    def test_a_watcher_that_breaks_never_fails_the_test_it_watches(self):
        def broken():
            raise OSError('no counters')
        record = ml.Watch(interval=.001, meter=broken).start().close()
        self.assertEqual(record['error'], 'OSError: no counters')
        self.assertIn('nobody measured', ml.crash_evidence(record))


class ByHand(unittest.TestCase):
    def meter(self, *samples):
        rest = list(samples)
        return lambda: mock.Mock(sample=lambda: rest.pop(0) if len(rest) > 1 else rest[0])

    def test_waiting_takes_three_quiet_looks_in_a_row(self):
        now, said = [0.0], []

        def sleep(seconds):
            now[0] += seconds
        meter = self.meter(sample(), sample(), GAME, GAME, sample())
        self.assertTrue(ml.wait_quiet(100, 3, meter=meter, say=said.append, clock=lambda: now[0], sleep=sleep))
        self.assertEqual(now[0], 7 * 3)
        self.assertEqual(said, ['busy: another game is open: gmod_win64.exe'])  # said once, not at every look
        self.assertFalse(ml.wait_quiet(30, 3, meter=self.meter(GAME), say=said.append, clock=lambda: now[0], sleep=sleep))

    def run_main(self, *arguments, meter):
        out = io.StringIO()
        with mock.patch.object(ml, 'Meter', meter), mock.patch.object(ml.time, 'sleep'), contextlib.redirect_stdout(out), \
                contextlib.redirect_stderr(io.StringIO()):
            return ml.main(list(arguments)), out.getvalue()

    def test_the_answer_and_the_exit_code(self):
        self.assertEqual(self.run_main(meter=self.meter(sample())), (0, 'quiet\n'))
        self.assertEqual(self.run_main(meter=self.meter(GAME)), (1, 'busy: another game is open: gmod_win64.exe\n'))
        code, text = self.run_main('--json', meter=self.meter(GAME))
        self.assertEqual((code, json.loads(text)['quiet']), (1, False))
        self.assertEqual(self.run_main(meter=self.meter(sample(gpu=None)))[0], 2)


if __name__ == '__main__':
    unittest.main()
