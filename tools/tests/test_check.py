"""tools/check.py and what it is made of: what a change selects, what is remembered and when that ends, that no test gets
lost when a file is cut into parts, and how many jobs somebody at the computer leaves. In made-up repositories."""
import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path
from unittest import mock

REPO = Path(__file__).resolve().parents[2]
SCRATCH = REPO / 'out' / 'tmp'
sys.path[:0] = [str(REPO / 'tools'), str(REPO / 'tools' / 'lib')]
import check  # noqa: E402
import courtesy  # noqa: E402
import native_checks  # noqa: E402
import remembered  # noqa: E402

READS = '''import pathlib, unittest
DATA = pathlib.Path(__file__).parents[2] / 'data'
class A(unittest.TestCase):
    def test_one(self):
        self.assertIn('good', (DATA / 'one.txt').read_text())
    def test_copied(self):
        import shutil, tempfile
        with tempfile.TemporaryDirectory(dir=DATA.parent / 'out/tmp') as folder:
            shutil.copy2(DATA / 'copied.txt', folder)
    def test_two(self):
        self.assertTrue(DATA.is_dir())
'''
LISTS = '''import pathlib, unittest
class B(unittest.TestCase):
    def test_folder(self):
        self.assertLess(len(list((pathlib.Path(__file__).parents[2] / 'more').glob('*.txt'))), 9)
'''
RUNS = '''import pathlib, subprocess, sys, unittest
ROOT = pathlib.Path(__file__).parents[2]
class C(unittest.TestCase):
    def test_program(self):
        subprocess.run([sys.executable, '-I', '-B', str(ROOT / 'tools' / 'program.py')], check=True)
'''


class Repository(unittest.TestCase):
    def setUp(self):
        SCRATCH.mkdir(parents=True, exist_ok=True)
        folder = tempfile.TemporaryDirectory(prefix='check-', dir=SCRATCH, ignore_cleanup_errors=True)
        self.addCleanup(folder.cleanup)
        self.root, self.cache, self.said = Path(folder.name) / 'r', Path(folder.name) / 'cache', []
        self.write({'.gitignore': '/out/\n__pycache__/\n', 'data/one.txt': 'good\n', 'more/x.txt': 'x\n', 'notes.md': 'n\n',
                    'tools/tests/test_reads.py': READS, 'tools/tests/test_lists.py': LISTS, 'tools/tests/test_runs.py': RUNS,
                    'tools/program.py': "import sys\nsys.path.insert(0, __file__[:-10])\nimport helper\nopen(helper.ROOT / 'data' / 'two.txt')\n",
                    'tools/helper.py': "import pathlib\nROOT = pathlib.Path(__file__).parents[1]\n", 'data/two.txt': '2\n', 'data/copied.txt': 'c\n'})
        self.git('init', '-q', '-b', 'main')
        self.commit()
        self.git('branch', 'origin-main')

    def write(self, files):
        for name, text in files.items():
            (self.root / name).parent.mkdir(parents=True, exist_ok=True)
            (self.root / name).write_text(text, encoding='utf-8', newline='\n')
        time.sleep(0.03)     # a file as new as the run itself is taken for one that changed meanwhile

    def git(self, *args):
        subprocess.run(['git', '-c', 'user.name=t', '-c', 'user.email=t@example.com', '-c', 'commit.gpgsign=false',
                        '-c', 'core.autocrlf=false', *args], cwd=self.root, check=True, capture_output=True)

    def commit(self):
        self.git('add', '-A')
        self.git('commit', '-q', '-m', 'c')

    def go(self, base='origin-main', only=None):
        """One run: (test files run, remembered, left out, failures)."""
        checks = check.Checks(self.root, self.cache, True, self.said.append)
        checks.units, checks.remembered = [], []
        try:
            left = checks.plan_tests({} if only else checks.changed(base), only)
            run = sorted(Path(p).stem for p in checks.modules)
            checks.run(2)
            return run, sorted(Path(p).stem for p in checks.passed), left, checks.failures
        finally:
            checks.memory.close()


class SelectionTests(Repository):
    def test_a_name_that_no_test_has(self):
        checks = check.Checks(self.root, self.cache, True, self.said.append)
        checks.units, checks.remembered = [], []
        try:
            self.assertEqual(checks.unknown(['test_reads', 'test_l*']), [])
            self.assertEqual(checks.unknown(['test_reads,test_lists', 'test_reads']), ['test_reads,test_lists'])
        finally:
            checks.memory.close()

    def test_a_pass_counts_until_something_it_read_changes(self):
        everything = ['test_*']
        self.assertEqual(self.go(only=everything), (['test_lists', 'test_reads', 'test_runs'], [], 0, []))
        self.assertEqual(self.go(only=everything), ([], ['test_lists', 'test_reads', 'test_runs'], 0, []))
        self.assertEqual(self.go(), ([], [], 3, []))
        self.write({'notes.md': 'another\n'})              # read by nothing
        self.assertEqual(self.go(), ([], [], 3, []))
        self.write({'data/one.txt': 'good too\n'})         # read by one test
        self.assertEqual(self.go(), (['test_reads'], [], 2, []))
        self.assertEqual(self.go(), ([], ['test_reads'], 2, []))
        self.commit()                                      # the same bytes, committed
        self.assertEqual(self.go(), ([], ['test_reads'], 2, []))
        self.write({'data/copied.txt': 'd\n'})             # copied by Windows itself, never opened in Python
        self.assertEqual(self.go(), (['test_reads'], [], 2, []))
        self.write({'more/new.txt': 'new\n'})              # a new file in a folder a test lists
        self.assertEqual(self.go(), (['test_lists'], ['test_reads'], 1, []))
        self.write({'tools/helper.py': "import pathlib\nROOT = pathlib.Path(__file__).parents[1]  # changed\n"})
        self.assertEqual(self.go(), (['test_runs'], ['test_lists', 'test_reads'], 0, []))   # through a started program

    def test_a_file_that_ran_in_parts_is_chosen_by_what_any_part_read(self):
        self.go(only=['test_*'])
        self.write({'tools/tests/test_reads.py': READS + '# changed\n'})
        names = ['test_reads.A.test_one', 'test_reads.A.test_copied', 'test_reads.A.test_two']
        parts = [([names[0]], None, 1.0), ([names[1]], None, 1.0), (None, names[:2], 1.0)]
        with mock.patch.object(check, 'cut', lambda *_: parts):
            self.assertEqual(self.go(), (['test_reads'], [], 2, []))
        for name in ('data/one.txt', 'data/copied.txt'):    # each read by one part, and one of them is the oldest record
            self.commit()
            self.git('branch', '-f', 'origin-main')
            self.assertEqual(self.go(), ([], [], 3, []))
            self.write({name: 'good, again\n'})
            self.assertEqual(self.go(), (['test_reads'], [], 2, []), name)

    def test_a_failure_is_told_and_not_remembered(self):
        self.write({'data/one.txt': 'bad\n'})
        run, passed, _, failures = self.go()
        self.assertEqual((run, passed, failures), (['test_reads'], [], ['test_reads.A.test_one']))
        self.assertTrue(any('FAILED test_reads: 2 passed, 1 FAILED' in line for line in self.said), self.said)
        self.said.clear()
        self.assertEqual(self.go()[3], ['test_reads.A.test_one'])  # only this one runs again
        self.assertTrue(any('(2 of them remembered)' in line for line in self.said), self.said)

    def test_what_changes_while_it_runs_is_not_remembered(self):
        self.write({'tools/tests/test_reads.py': READS.replace("'good', (DATA", "'', (DATA").replace(
            'self.assertTrue(DATA', "(DATA / 'one.txt').write_text('written meanwhile'); self.assertTrue(DATA")})
        self.assertEqual(self.go()[:2], (['test_reads'], []))
        self.assertEqual(self.go()[:2], (['test_reads'], []))

    def test_a_new_test_and_one_without_a_start(self):
        self.write({'tools/tests/test_new.py': '''import unittest
class Skips(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        raise unittest.SkipTest('not here')
    def test_a(self):
        pass
class Breaks(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        raise ValueError('broken fixture')
    def test_b(self):
        pass
'''})
        run, _, _, failures = self.go()
        self.assertEqual((run, failures), (['test_new'], ['setUpClass (test_new.Breaks)']))
        self.assertTrue(any('0 passed, 1 skipped, 1 FAILED' in line for line in self.said), self.said)

    @unittest.skipUnless(remembered.find_program('luajit'), 'LuaJIT is not installed')
    def test_what_lua_opened_counts(self):
        self.write({'data/part.lua': 'return 1\n', 'tools/tests/h.lua': 'local f = arg[1] .. "/da" .. "ta/part.lua"\nassert(loadfile(f))\n',
                    'tools/tests/test_lua.py': '''import pathlib, subprocess, unittest
HERE = pathlib.Path(__file__).parent
class L(unittest.TestCase):
    def test_it(self):
        subprocess.run([%r, str(HERE / 'h.lua'), HERE.parents[1].as_posix()], check=True)
''' % remembered.find_program('luajit')})
        self.go(only=['test_*'])
        self.git('add', '-A')
        self.git('commit', '-q', '-m', 'c')
        self.git('branch', '-f', 'origin-main')
        self.write({'tools/tests/h.lua': 'local f = arg[1] .. "/data/part.lua" -- the harness\nassert(loadfile(f))\n'})
        self.assertEqual(self.go()[0], ['test_lua'])     # LuaJIT opens the script it is started with itself
        self.write({'data/part.lua': 'return 2\n', 'data/one.txt': 'good again\n'})
        self.assertEqual(self.go()[0], ['test_lua', 'test_reads'])
        self.assertEqual(self.go()[:2], ([], ['test_lua', 'test_reads']))

    def test_the_first_choice_for_a_test_that_never_ran_is_small(self):
        self.write({'tools/tests/test_by_name.py': "import unittest\nNAME = 'x.txt'\n", 'data/one.txt': 'good!\n',
                    'tools/tests/test_by_folder.py': "import unittest\nP = 'data/' + '*.txt'\n"})
        self.git('add', '-A')
        self.git('commit', '-q', '-m', 'c')
        self.git('branch', '-f', 'origin-main')
        checks = check.Checks(self.root, self.cache, True, self.said.append)
        self.addCleanup(checks.memory.close)
        for changed, chosen, by_folder in (({'more/x.txt': 'M'}, ['test_by_name'], 1),
                                           ({'data/one.txt': 'M'}, ['test_reads'], 1)):
            checks.units = []
            checks.plan_tests(changed)
            self.assertEqual((sorted(Path(p).stem for p in checks.modules), checks.by_folder), (chosen, by_folder), changed)


@unittest.skipUnless(os.name == 'nt' and shutil.which('powershell'), 'needs Windows PowerShell')
class CompleteRunTests(Repository):
    """tools\\test.ps1 -SkipNative in a repository of three test files."""
    def setUp(self):
        super().setUp()
        for name in ('test.ps1', 'check.py', 'lib/courtesy.py', 'lib/machine_load.py', 'lib/native_checks.py', 'lib/remembered.py',
                     'lib/suite_worker.py', 'lib/suite_trace.lua', 'lib/hidden_desktop.py'):
            (self.root / 'tools' / name).parent.mkdir(exist_ok=True)
            shutil.copyfile(REPO / 'tools' / name, self.root / 'tools' / name)

    def complete(self, *args):
        done = subprocess.run(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', str(self.root / 'tools/test.ps1'),
                               '-SkipNative', *args], cwd=self.root, capture_output=True, text=True, encoding='utf-8', errors='replace',
                              env=dict(os.environ, NL_CHECK_CACHE=str(self.cache)))
        return done.returncode, done.stdout + done.stderr

    def test_it_runs_everything_each_time_and_tells_a_failure(self):
        for _ in range(2):
            code, said = self.complete()
            self.assertEqual(code, 0, said)
            self.assertIn('Python: 5 tests passed in 3 files', said)
            self.assertIn('All checks passed.', said)
            self.assertNotIn('remembered', said)
        code, said = self.complete('-Reuse')
        self.assertEqual((code, 'remembered from unchanged inputs: 5 tests' in said), (0, True), said)
        self.write({'data/one.txt': 'bad\n', 'tools/tests/test_broken.py': 'import nothing_of_this_name\n'})
        code, said = self.complete('-Reuse')
        self.assertEqual(code, 1, said)
        for text in ('FAILED test_reads', 'nothing_of_this_name', '1 step(s) failed'):
            self.assertIn(text, said)


class PartsTests(unittest.TestCase):
    def test_every_test_is_in_exactly_one_part(self):
        times = {'t%d' % i: float(i) for i in range(20)}
        parts = check.cut(None, times, 1.0)
        self.assertGreater(len(parts), 5)
        named = [t for only, _, _ in parts[:-1] for t in only]
        self.assertEqual(len(named), len(set(named)))
        self.assertEqual((parts[-1][0], sorted(parts[-1][1])), (None, sorted(named)))   # the last one takes the rest
        some = ['t19', 't18', 't17', 'unknown']
        parts = check.cut(some, times, 1.0)
        self.assertEqual(sorted(t for only, _, _ in parts for t in only), sorted(some))
        self.assertEqual(check.cut(None, {}, 3.0), [(None, None, 3.0)])
        self.assertEqual(check.cut(['t1'], times, 3.0), [(['t1'], None, 1.0)])


class NamesTests(Repository):
    def test_the_paths_a_python_file_names(self):
        text = remembered.strings_of('"""Reads docs/a.md."""\n# and docs/b.md\nX = TOP / "docs" / name / "c" / "d.md"\nY = {"docs": 1}\n')
        self.assertEqual(sorted(text.split('\n')), ['./c/d.md', './docs', 'docs'])

    def test_what_a_started_program_may_read(self):
        reach = remembered.Reach(remembered.Checkout(self.root))
        root = str(self.root)

        def child(*command, folder=root, scripts=None):
            return reach.of_child({'executable': '', 'command': list(command), 'folder': folder}, scripts or {})
        self.assertEqual(child('python', '-B', root + '/tools/program.py'),
                         {('r', 'tools/program.py'), ('r', 'tools/helper.py'), ('r', 'data/two.txt')})
        self.assertEqual(child('git', 'status'), {('g', '')})
        self.assertEqual(child('git', '-C', root + '/out/tmp/x', 'log'), set())
        self.assertEqual(child('git', '-C', root + '/out/tmp/x', 'apply', root + '/data/two.txt'), {('r', 'data/two.txt')})
        self.assertEqual(child('luajit', root + '/tools/program.py', 'x'), {('r', 'tools/program.py')})
        self.assertEqual(child('git', 'rev-parse', '--git-common-dir'), set())
        script = os.path.join(root, 'out', 'tmp', 'run.ps1')
        self.assertEqual(child('powershell', '-File', script, scripts={script: "& cl.exe (Join-Path $Repo 'data/one.txt')"}),
                         {('r', 'data/one.txt')})

    def test_a_changed_file_has_the_id_git_will_give_it(self):
        self.write({'data/one.txt': 'other\n', 'data/new.txt': 'new\n'})
        before = remembered.Checkout(self.root)
        self.commit()
        after = remembered.Checkout(self.root)
        self.assertEqual(before.ids, after.ids)
        self.assertEqual(before.sign('t', 'data'), after.sign('t', 'data'))
        self.assertNotEqual(before.sign('g', ''), after.sign('g', ''))
        self.assertEqual([before.sign('a', p) for p in ('data', 'nothing', 'data/new.txt')], ['folder', '-', 'file 4'])

    def test_touches(self):
        inputs = [['r', 'a/One.txt', ''], ['l', 'b', ''], ['t', 'c', '']]
        checkout = remembered.Checkout(self.root)
        for changed, found in (({'A/one.txt': 'M'}, ['A/one.txt']), ({'b/x': 'M'}, []), ({'b/x': 'N'}, ['b/x']),
                               ({'c/d/e': 'M'}, ['c/d/e']), ({'cc/d': 'N'}, [])):
            self.assertEqual(remembered.touches(checkout, inputs, changed), found, changed)


class CourtesyTests(unittest.TestCase):
    def test_a_person_at_the_computer_comes_first(self):
        with mock.patch.dict(os.environ, {'GITHUB_ACTIONS': ''}), mock.patch.object(os, 'cpu_count', lambda: 32):
            for game, away, jobs in ((True, 1e6, 4), (False, 10.0, 4), (False, 1e6, 12)):
                with mock.patch.object(courtesy, 'game_running', lambda game=game: game), \
                        mock.patch.object(courtesy, 'seconds_away', lambda away=away: away):
                    self.assertEqual(courtesy.by_people()[0], jobs)
            with mock.patch.dict(os.environ, {'GITHUB_ACTIONS': 'true'}):
                self.assertEqual(courtesy.by_people()[0], 32)

    def test_the_build_script_gets_its_number(self):
        """tools/build.ps1 asks for it from another folder; without an answer CMake would take every processor."""
        line = re.search(r"python ((?:-\w+ )+)\(Join-Path \$PSScriptRoot 'lib\\courtesy\.py'\) --number",
                         (REPO / 'tools/build.ps1').read_text(encoding='utf-8-sig'))
        done = subprocess.run([sys.executable, *line[1].split(), str(REPO / 'tools/lib/courtesy.py'), '--number'],
                              cwd=tempfile.gettempdir(), capture_output=True, text=True)
        self.assertRegex(done.stdout.strip(), r'^[1-9]\d*$', done.stderr[-300:])

    @unittest.skipUnless(os.name == 'nt', 'asks Windows for the free memory')
    def test_short_memory_means_fewer_jobs(self):
        with mock.patch.object(courtesy, 'by_people', lambda: (12, 'nobody')):
            for free, jobs in ((60000, 12), (courtesy.SPARE + 3 * courtesy.EACH, 3), (100, 1)):
                with mock.patch.object(courtesy.machine_load, 'free_memory', lambda free=free: (free, 99999)):
                    self.assertEqual(courtesy.jobs()[0], jobs)


class NativeTests(Repository):
    def test_the_sources_of_a_binary(self):
        self.write({'loader/a.cpp': 'a\n', 'loader/a.h': 'a\n', 'loader/CMakeLists.txt': 'c\n', 'loader/run.py': "print('data/one.txt')\n"})
        self.commit()
        checkout = remembered.Checkout(self.root)
        native = native_checks.Native(checkout, remembered.Reach(checkout), {}, print)
        native.build.mkdir(parents=True)
        (native.build / 'build.ninja').write_text('build x\\a.exe a.pdb: LINK a.obj | b\nbuild m5\\e.dll e.lib: LINK e.obj\nbuild a.obj: CXX a.cpp\n')
        source, header = (self.root / 'loader/a.cpp'), os.path.relpath(self.root / 'loader/a.h', native.build).replace('\\', '/')
        native.ask = lambda name, *args: f'a.obj: #deps 1, deps mtime 1 (VALID)\n    {header}\n\n' if args[1] == 'deps' else f'a.obj\n{source}\n'
        top = native.build.as_posix()
        self.assertEqual(native.binaries([top + '/x/a.exe', '--flag']), ['x/a.exe'])
        self.assertEqual(native.binaries(['python', top + '/m5']), ['m5/e.dll'])
        # A script that is given only the checkout, and puts the places of the build's files together itself.
        self.write({'loader/try.ps1': "$other = Join-Path $fixtures 'E.dll'\n"})
        self.assertEqual(native.binaries(['powershell', '-File', (self.root / 'loader/try.ps1').as_posix()]), ['m5/e.dll'])
        self.assertEqual(native.binaries(['python', (self.root / 'loader/run.py').as_posix()]), [])
        self.assertEqual({p for _, p in native.inputs([top + '/x/a.exe', (self.root / 'loader/run.py').as_posix()])},
                         {'loader/a.cpp', 'loader/a.h', 'loader/CMakeLists.txt', 'loader/run.py', 'data/one.txt'})


    def native(self, commands, results):
        """native() of a checkout whose build has `commands`, with `results` from CTest: (what was said, what is remembered)."""
        self.write({'loader/CMakeLists.txt': 'one\n', 'loader/a.cpp': 'a\n'})
        self.commit()
        self.git('branch', '-f', 'origin-main')
        self.write({'loader/CMakeLists.txt': 'two\n'})
        asked = []

        class Build(native_checks.Native):
            def configured(self):
                return True

            def ask(self, name, *args):
                asked.append((name, args[0]))
                tests = commands if ('ninja', 'build.ninja') in asked else {}
                return json.dumps({'tests': [{'name': n, 'command': c} for n, c in tests.items()]}) if name == 'ctest' else ''

            def binaries(self, command):
                return []

            def run(self, names, commands, jobs, folder):
                return 0.0, {n: results[n] for n in names}
        checks = check.Checks(self.root, self.cache, True, self.said.append)
        try:
            with mock.patch.object(native_checks, 'Native', Build), mock.patch.object(checks, 'compiler_environment', dict):
                checks.native(checks.changed('origin-main'), 2, False)
            return '\n'.join(self.said), [n for n in results if checks.memory.all('ctest ' + n)]
        finally:
            checks.memory.close()

    def test_a_native_test_has_a_name_too(self):
        class Build:
            def __init__(self, *_):
                pass

            def tests(self):
                return {'nl_tests': ['x'], 'nl_other': ['y']}
        checks = check.Checks(self.root, self.cache, True, self.said.append)
        checks.units, checks.remembered = [], []
        try:
            with mock.patch.object(native_checks, 'Native', Build), mock.patch.object(checks, 'compiler_environment', dict):
                self.assertEqual(checks.unknown(['nl_tests']), ['nl_tests'])    # not asked for native tests
                checks.plan_ctest('win64-debug', 2, ['nl_t*'])
            self.assertEqual(checks.unknown(['nl_tests', 'nl_o*', 'nl_x']), ['nl_x'])
            self.assertEqual(len(checks.units), 1)
        finally:
            checks.memory.close()

    def test_a_changed_cmake_file_brings_its_new_tests_and_a_skip_is_no_pass(self):
        said, kept = self.native({'new': ['x'], 'skips': ['y']}, {'new': (True, 0.1, '', 'run'), 'skips': (True, 0.0, '', 'notrun')})
        self.assertIn('native: 1 of 2 tests passed, 1 skipped: skips', said)
        self.assertEqual(kept, ['new'])


class MemoryTests(unittest.TestCase):
    def test_it_keeps_the_newest_and_survives_damage(self):
        SCRATCH.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(dir=SCRATCH, ignore_cleanup_errors=True) as folder:
            path = Path(folder) / 'checks.sqlite'
            memory = remembered.Memory(path)
            for number in range(remembered.KEPT + 3):
                memory.put('x', 'tools', {'n': number, 'inputs': []})
                time.sleep(0.002)
            self.assertEqual([e['n'] for e in memory.all('x')], list(range(remembered.KEPT + 2, 2, -1)))
            memory.close()
            path.write_bytes(b'no database at all, but long enough to be read as one' * 40)
            memory = remembered.Memory(path)
            self.assertEqual(memory.all('x'), [])
            memory.close()

    def test_the_tools_text_is_the_same_in_every_process(self):
        code = "import sys; sys.path.insert(0, %r); import remembered; print(remembered.tools_state())" % str(REPO / 'tools/lib')
        found = {subprocess.run([sys.executable, '-c', code], capture_output=True, text=True, check=True,
                                env=dict(os.environ, PYTHONHASHSEED=seed)).stdout for seed in ('1', '2')}
        self.assertEqual(len(found), 1, json.dumps(sorted(found)))


if __name__ == '__main__':
    unittest.main()
