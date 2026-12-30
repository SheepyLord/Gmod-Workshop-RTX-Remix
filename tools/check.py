"""Runs the smallest set of checks that can catch a mistake in what a branch changed (AGENTS.md, "Build and test"): the
repository's conventions, the test files that read or name a changed file, the index of a changed package part, the
native build and its tests when their sources changed. They run side by side on a hidden desktop at idle priority. A
pass is remembered by the content of everything it read, for all worktrees of the clone: unchanged inputs are never
tested twice. Prints one line per check and one "not run" line, ready for a pull request. See check.py.md.

  python tools/check.py                      what the branch changed since origin/main, uncommitted changes included
  python tools/check.py --plan               says what would run
  python tools/check.py --only test_lights   these test files, whatever changed
  python tools/check.py --root <checkout>    another worktree, also one that does not have this script yet
"""
from __future__ import annotations

import argparse
import fnmatch
import json
import os
import queue
import re
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

TOOLS = Path(__file__).resolve().parent
sys.path.insert(0, str(TOOLS / 'lib'))
import courtesy  # noqa: E402
import native_checks  # noqa: E402
import remembered  # noqa: E402

LONG = 15.0              # seconds: a test file that takes longer is cut into parts of about this length
TIMEOUT = 1500
SHORT = 12               # more test files than this are told in one line
TEST_FILE = re.compile(r'tools/(?:[^/]+/)*tests/test[^/]*\.py')
COMPILER_SCRIPT = ("$ErrorActionPreference = 'Stop'; Import-Module '%s'; Enter-VsDevEnv; $found = @{}; "
                   "Get-ChildItem env: | ForEach-Object { $found[$_.Name] = $_.Value }; $found | ConvertTo-Json -Compress")


class Unit:
    """One program to run: a label, how long it should take, the call that runs it, how many jobs it is worth."""

    def __init__(self, label, seconds, call, slots=1):
        self.label, self.seconds, self.call, self.slots = label, seconds, call, slots
        self.result, self.error = None, None


class Checks:
    def __init__(self, root, cache=None, reuse=True, say=print):
        self.root, self.reuse, self.say = Path(os.path.abspath(root)), reuse, say
        self.checkout = remembered.Checkout(self.root)
        self.reach = remembered.Reach(self.checkout)
        self.tools = remembered.tools_state()
        self.outside = remembered.uninteresting()
        place = cache or os.environ.get('NL_CHECK_CACHE') or remembered.main_checkout(self.root) / 'out' / 'cache'
        self.memory = remembered.Memory(Path(place) / 'checks.sqlite')
        (self.root / 'out' / 'tmp').mkdir(parents=True, exist_ok=True)
        self.scratch = Path(tempfile.mkdtemp(prefix='c', dir=self.root / 'out' / 'tmp'))
        self.lines, self.failures, self.count, self.compiler = [], [], 0, None
        self.brief, self.short, self.counted = False, [], {'passed': 0, 'skipped': {}}
        self.registered = {}      # the native tests of a build, with --ctest
        self.lock = threading.Lock()

    # ------------------------------------------------------------ what changed

    def changed(self, base) -> dict[str, str]:
        """Path -> 'M' for a file the branch or an uncommitted edit changed, 'N' for one that came, went or moved."""
        root, found = self.root, {}
        since = remembered.run_git(root, 'merge-base', base, 'HEAD').decode().strip()
        fields = remembered.run_git(root, 'diff', '--name-status', '--no-renames', '-z', since, 'HEAD').split(b'\0')
        for status, name in zip(fields[::2], fields[1::2]):
            found[name.decode('utf-8', 'surrogateescape')] = 'M' if status == b'M' else 'N'
        for name in self.checkout.dirty:
            same = name.lower() in self.checkout.ids and name.lower() in self.checkout.tracked
            found[name] = found.get(name, 'M') if same else 'N'
        return found

    # ------------------------------------------------------------ the Python tests

    def test_files(self):
        return [p for p in self.checkout.names.values() if TEST_FILE.fullmatch(p)
                and not {'__pycache__', 'out', 'build'} & set(p.split('/'))]

    def unknown(self, only):
        """The names among `only` that no test has: neither a test file nor, with --ctest, a registered native test."""
        names = [Path(p).stem for p in self.test_files()] + list(self.registered)
        return [p for p in only if not any(fnmatch.fnmatch(n, p) for n in names)]

    def plan_tests(self, changed, only=None):
        """Which test files a change can break, what of them is remembered, and the units for the rest."""
        self.modules, self.passed, self.by_folder, left = {}, {}, 0, 0
        for path in sorted(self.test_files()):
            entries = self.memory.all('tests ' + path)
            if only is not None:
                hits = [path] if any(fnmatch.fnmatch(Path(path).stem, p) for p in only) else []
            elif changed is None:
                hits = [path]
            elif entries:
                hits = remembered.touches(self.checkout, remembered.all_inputs(entries), changed)
            else:                # never run under this script: only what it plainly names, a run teaches the rest
                hits, folder = self.reach.first_choice(path, changed)
                self.by_folder += folder
            if not hits:
                left += 1
                continue
            covered, loaded, made = {}, None, None
            for entry in entries if self.reuse else ():
                if remembered.still_true(self.checkout, self.tools, entry):
                    covered = {**entry['tests'], **covered}
                    loaded, made = loaded or entry['loaded'], made or entry['made']
            times = {}
            for entry in entries:
                for test, (_, seconds, _) in entry['tests'].items():
                    times.setdefault(test, seconds)
            todo = None if loaded is None else [t for t in loaded if t not in covered]
            module = {'path': path, 'why': hits, 'covered': covered, 'loaded': loaded, 'made': made, 'results': {}, 'bad': [],
                      'seconds': 0.0, 'units': 0}
            if todo == []:
                self.passed[path] = module
                continue
            self.modules[path] = module
            guess = max(1.0, (self.root / path).stat().st_size / 4000)
            for part, without, seconds in cut(todo, times, guess):
                module['units'] += 1
                self.units.append(Unit(path, seconds, lambda p=path, o=part, w=without: self.run_tests(p, o, w)))
        return left

    def run_tests(self, path, only, without):
        with self.lock:
            self.count += 1
            folder = self.scratch / str(self.count)
        for name in ('t', 'c'):
            (folder / name).mkdir(parents=True)
        group = self.root / Path(path).parent.parent
        request = {'module': Path(path).stem, 'group': str(group), 'only': only, 'without': without,
                   'scratch': str(self.root / 'out' / 'tmp'), 'result': str(folder / 'result.json'),
                   'lua_trace': str(folder / 'lua.txt'), 'compiled': str(folder / 'c')}
        (folder / 'request.json').write_text(json.dumps(request), encoding='utf-8')
        env = dict(os.environ, TEMP=str(folder / 't'), TMP=str(folder / 't'), NL_TRACE_FILES=request['lua_trace'],
                   LUA_INIT='@' + str(TOOLS / 'lib' / 'suite_trace.lua'))
        if self.needs_compiler(path):
            env = with_compiler(env, self.compiler_environment())
            env['CL'] = ('/sourceDependencies "%s" %s' % (request['compiled'], env.get('CL', ''))).strip()
        code, log = run_logged([sys.executable, str(TOOLS / 'lib' / 'suite_worker.py'), str(folder / 'request.json')],
                               folder / 'log.txt', group, env)
        try:
            data = json.loads((folder / 'result.json').read_text(encoding='utf-8'))
        except (OSError, ValueError):
            data = None
        return {'path': path, 'code': code, 'log': log, 'data': data, 'folder': folder}

    def needs_compiler(self, path):
        """Whether a test file, or a helper beside it, starts the C++ compiler through VsDevEnv.psm1."""
        home = os.path.dirname(path).lower()
        return any('VsDevEnv' in self.checkout.text(p) for k, p in self.reach.of_test(path)
                   if k == 'r' and os.path.dirname(p).lower() == home)

    def compiler_environment(self):
        """What vcvars64.bat sets: asked once per installed compiler (three to six seconds), then remembered."""
        with self.lock:
            if self.compiler is None:
                entry = next((e for e in self.memory_in_thread('compiler') if e['tools'] == self.tools), None)
                if entry:
                    self.compiler = entry['found']
                else:
                    script = COMPILER_SCRIPT % str(TOOLS / 'lib' / 'VsDevEnv.psm1').replace("'", "''")
                    done = subprocess.run(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', script],
                                          capture_output=True, text=True, encoding='utf-8', errors='replace')
                    self.compiler = compiler_changes(json.loads(done.stdout)) if done.returncode == 0 else {}
                    if self.compiler:
                        self.memory_in_thread('compiler', {'found': self.compiler, 'inputs': []})
            return self.compiler

    def memory_in_thread(self, name, data=None):
        """SQLite wants its connection used by one thread: another one opens its own."""
        memory = remembered.Memory(self.memory.path)
        try:
            return memory.all(name) if data is None else memory.put(name, self.tools, data)
        finally:
            memory.close()

    def tests_done(self, unit):
        """Takes in one finished unit: its results, its failures, and the pass to remember."""
        got, module = unit.result, self.modules[unit.label]
        data = got['data']
        module['units'] -= 1
        if data is None:
            module['bad'].append([unit.label, 'exit code %s, no result' % got['code'], tail(got['log'])])
            return
        module['loaded'] = data['loaded']
        module['results'].update(data['results'])
        module['bad'] += data['bad']
        module['seconds'] += data['seconds']
        if not data['bad']:
            shutil.rmtree(got['folder'], ignore_errors=True)
        good = {t: r for t, r in data['results'].items() if r[0] in ('ok', 'skip')}
        inputs = remembered.inputs_of(self.checkout, self.reach, data, self.outside)
        if good and not any(self.checkout.changed_since_taken(p) for k, p, _ in inputs if k == 'r'):
            self.memory.put('tests ' + unit.label, self.tools, {'tests': good, 'loaded': data['loaded'], 'inputs': inputs,
                                                                'import': data['import'], 'used': data['used']})

    def tests_line(self, module):
        """The report of a test file once its last unit is in."""
        results = {**module['covered'], **module['results']}
        lost = [t for t in module['loaded'] or () if results.get(t, ['lost'])[0] == 'lost']
        module['bad'] += [[t, 'NEVER RAN', ''] for t in lost]
        skipped = sum(1 for r in results.values() if r[0] == 'skip')
        good = sum(1 for r in results.values() if r[0] == 'ok')
        text = '%s: %d passed' % (Path(module['path']).stem, good) + (', %d skipped' % skipped if skipped else '')
        if module['covered']:
            text += ' (%d of them remembered)' % len(module['covered'])
        broken = len({b[0] for b in module['bad']})
        self.counted['passed'] += good
        for result in results.values():
            if result[0] == 'skip':
                self.counted['skipped'][result[2]] = self.counted['skipped'].get(result[2], 0) + 1
        if self.brief and not broken:
            self.short.append((Path(module['path']).stem, good, skipped, module['seconds']))
            return
        self.line(not broken, text + (', %d FAILED' % broken if broken else ''), module['seconds'], module['bad'])

    # ------------------------------------------------------------ the other checks

    def plan_command(self, name, label, command, inputs, extra=''):
        """A program whose exit code is the result, remembered by the inputs named here."""
        signed = [[k, p, self.checkout.sign(k, p)] for k, p in inputs]
        tools = remembered.short(self.tools + extra)
        entries = self.memory.all(name)
        if self.reuse and any(remembered.still_true(self.checkout, tools, dict(e, inputs=signed)) and e['inputs'] == signed
                              for e in entries):
            self.remembered.append(label)
            return
        seconds = entries[0]['seconds'] if entries else 10.0
        self.units.append(Unit(label, seconds, lambda: self.run_command(name, label, command, signed, tools)))

    def run_command(self, name, label, command, signed, tools):
        with self.lock:
            self.count += 1
            folder = self.scratch / str(self.count)
        folder.mkdir(parents=True)
        began = time.monotonic()
        code, log = run_logged(command, folder / 'log.txt', self.root, dict(os.environ, TEMP=str(folder), TMP=str(folder)))
        return {'code': code, 'log': log, 'seconds': time.monotonic() - began, 'name': name, 'signed': signed, 'tools': tools}

    def command_done(self, unit):
        got = unit.result
        if got['code'] == 0 and not any(self.checkout.changed_since_taken(p) for k, p, _ in got['signed'] if k == 'r'):
            self.memory.put(got['name'], got['tools'], {'inputs': got['signed'], 'seconds': got['seconds']})
        text = tail(got['log'])
        self.line(got['code'] == 0, unit.label, got['seconds'], [] if got['code'] == 0 else [[unit.label, 'exit code %d' % got['code'], text]])

    def plan_conventions(self):
        script = self.root / 'tools' / 'check_repo.py'
        if script.is_file():     # it also looks for this account's names: a pass is for this account
            self.plan_command('conventions', 'conventions (check_repo.py)', [sys.executable, '-I', '-B', str(script)],
                              [('t', '')], extra=os.path.expanduser('~'))

    def plan_packages(self, changed):
        """Every part of packages/ with a changed file: its index against its files (tools/inputs.py verify)."""
        parts = sorted({p.split('/')[1] for p in changed if re.match(r'packages/[^/]+/', p)})
        for part in parts:
            if f'packages/{part}/files.json' in self.checkout.ids:
                self.plan_command('package ' + part, 'package part %s (inputs.py verify)' % part,
                                  [sys.executable, '-I', '-B', str(self.root / 'tools' / 'inputs.py'), 'verify', '--part', part],
                                  [('t', 'packages/' + part), ('r', 'tools/inputs.py'), ('r', 'tools/recipe_inputs.py')])
        return parts

    def native(self, changed, jobs, plan):
        """The C++ tests a change can break. Those not remembered are built and run now, before the Python tests that
        use the built programs. Returns what the report says of them."""
        native = sorted(p for p in changed if p.startswith(native_checks.SOURCES) and not p.endswith('.md'))
        known = {n[6:]: self.memory.all(n)[0] for n in self.memory.names() if n.startswith('ctest ')}
        hit = {n for n, e in known.items() if remembered.touches(self.checkout, e['inputs'], changed)}
        if not native and not hit:
            return 'native build and tests (no source of theirs changed)'
        tools, build = self.tools, native_checks.Native(self.checkout, self.reach, None, self.say)
        if hit and not self.unknown_native(native, known):
            stale = {n for n in hit if not (self.reuse and any(remembered.still_true(self.checkout, tools, e)
                                                              for e in self.memory.all('ctest ' + n)))}
            if not stale:
                self.remembered.append('%d native tests' % len(hit))
                return None
            if plan:
                print('%-12s native: %s' % ('would run', ', '.join(sorted(stale))))
                return None
        elif plan:
            print('%-12s native: build, and the tests of %s' % ('would run', ', '.join(native[:4])))
            return None
        build.env = with_compiler(dict(os.environ), self.compiler_environment())
        if not build.configured():
            self.say('  configuring the Release build (none in this checkout yet)')
            build.configure()
        else:
            try:
                build.refresh()          # a changed CMakeLists.txt may register other tests than the last configuration
            except RuntimeError as error:
                self.line(False, 'native configuration', 0.0, [['native configuration', 'failed', str(error)]])
                return None
        commands = build.tests()
        inputs = {}
        for name, command in commands.items():
            if name in known and name in hit or name not in known:
                inputs[name] = build.inputs(command)
        names = sorted(n for n, found in inputs.items() if n in hit or remembered.touches(self.checkout, found, changed)
                       or not found)
        signed = {n: [[k, p, self.checkout.sign(k, p)] for k, p in inputs[n]] for n in names}
        names = [n for n in names if not (self.reuse and any(e['inputs'] == signed[n] and e['tools'] == tools
                                                             for e in self.memory.all('ctest ' + n)))]
        if not names:
            self.remembered.append('%d native tests' % len(signed))
            return None
        self.say('  native: building and running %s' % ', '.join(names[:12]) + (' and %d more' % (len(names) - 12) if len(names) > 12 else ''))
        folder = self.scratch / 'n'
        folder.mkdir(parents=True)
        try:
            built, results = build.run(names, commands, jobs, folder)
        except RuntimeError as error:
            self.line(False, 'native build', 0.0, [['native build', 'failed', str(error)]])
            return None
        bad = [[n, 'FAILED', tail(results[n][2])] if n in results else [n, 'never ran', ''] for n in names
               if n not in results or not results[n][0]]
        for name in names:       # after the build ninja knows every header, so what is remembered is complete
            if name in results and results[name][0]:
                build.cache, build.headers = {k: v for k, v in build.cache.items() if k == 'built'}, None
                break
        skipped = [n for n in names if n in results and results[n][0] and results[n][3] != 'run']
        for name in names:
            if name in results and results[name][0] and name not in skipped:   # a skipped test is no pass
                found = [[k, p, self.checkout.sign(k, p)] for k, p in build.inputs(commands[name])]
                if not any(self.checkout.changed_since_taken(p) for k, p, _ in found if k == 'r'):
                    self.memory.put('ctest ' + name, tools, {'inputs': found, 'seconds': results[name][1]})
        self.line(not bad, 'native: %d of %d tests passed%s (%s), build %s' % (
            len(names) - len(bad) - len(skipped), len(names),
            ', %d skipped: %s' % (len(skipped), ', '.join(skipped)) if skipped else '',
            ', '.join(names[:6]) + (', ...' if len(names) > 6 else ''), spell(built)),
            sum(r[1] for r in results.values()), bad)
        return None

    def plan_ctest(self, preset, jobs, only=None):
        """Every registered test of a build that build.ps1 has just made, as one unit: CTest keeps apart the tests that
        must not meet. A pass of the Release build is remembered like any other."""
        build = native_checks.Native(self.checkout, self.reach, with_compiler(dict(os.environ), self.compiler_environment()),
                                     self.say, preset)
        self.registered = build.tests()
        commands = {n: c for n, c in self.registered.items() if only is None or any(fnmatch.fnmatch(n, p) for p in only)}
        records = preset == native_checks.PRESET and build.configured()
        done = {}
        if records and self.reuse:
            for name, command in commands.items():
                signed = [[k, p, self.checkout.sign(k, p)] for k, p in build.inputs(command)]
                if any(e['inputs'] == signed and e['tools'] == self.tools for e in self.memory.all('ctest ' + name)):
                    done[name] = True
        names = [n for n in commands if n not in done]
        if done:
            self.remembered.append('%d native tests' % len(done))

        def call():
            folder = self.scratch / 'n'
            folder.mkdir(parents=True)
            began = time.monotonic()
            results = build.test(names, max(2, jobs), folder)
            return {'names': names, 'commands': commands, 'build': build, 'records': records, 'results': results,
                    'seconds': time.monotonic() - began}
        if names:
            self.units.append(Unit('ctest', 1e6, call, max(1, jobs // 2)))

    def ctest_done(self, unit):
        got, results = unit.result, unit.result['results']
        bad = [[n, 'FAILED', tail(results[n][2])] if n in results else [n, 'never ran', ''] for n in got['names']
               if n not in results or not results[n][0]]
        for name in got['names'] if got['records'] else ():
            if name in results and results[name][0] and results[name][3] == 'run':
                found = [[k, p, self.checkout.sign(k, p)] for k, p in got['build'].inputs(got['commands'][name])]
                if not any(self.checkout.changed_since_taken(p) for k, p, _ in found if k == 'r'):
                    self.memory.put('ctest ' + name, self.tools, {'inputs': found, 'seconds': results[name][1]})
        skipped = [n for n in results if results[n][3] != 'run' and results[n][0]]
        slow = sorted(((r[1], n) for n, r in results.items()), reverse=True)[:3]
        self.line(not bad, 'native: %d of %d registered tests passed%s; the longest: %s' % (
            len(got['names']) - len(bad) - len(skipped), len(got['names']),
            ' (%d skipped: %s)' % (len(skipped), ', '.join(skipped)) if skipped else '',
            ', '.join('%s %.0f s' % (n, s) for s, n in slow)), got['seconds'], bad)

    def unknown_native(self, native, known):
        """Whether a changed native source is in no remembered test's inputs: then the build has to say who uses it."""
        seen = {p.lower() for e in known.values() for k, p, _ in e['inputs'] if k == 'r'}
        return any(p.lower() not in seen for p in native)

    # ------------------------------------------------------------ running and reporting

    def line(self, good, text, seconds, bad=()):
        self.lines.append(good)
        self.say('- %s %s, %s' % ('ok' if good else 'FAILED', text, spell(seconds)))
        for name, kind, detail in bad:
            self.failures.append(name)
            self.say('    %s %s' % (kind, name))
            for row in detail.strip().splitlines()[-30:]:
                self.say('      ' + row[:400])

    def run(self, limit=None):
        """Starts the units, the longest first, as many at once as the computer has room for; the number follows what
        else happens on it."""
        waiting = sorted(self.units, key=lambda u: -u.seconds)
        done, running, checked, allowed = queue.Queue(), 0, 0.0, limit or 1

        def work(unit):
            try:
                unit.result = unit.call()
            except Exception as error:   # noqa: BLE001 - reported as this unit's failure
                unit.error = error
            done.put(unit)
        while waiting or running:
            if limit is None and time.monotonic() - checked > 3:
                allowed, checked = courtesy.jobs()[0], time.monotonic()
            while waiting and (not running or running + waiting[0].slots <= allowed and courtesy.room()):
                running += waiting[0].slots
                threading.Thread(target=work, args=(waiting.pop(0),), daemon=True).start()
            try:
                unit = done.get(timeout=1.0)
            except queue.Empty:
                continue
            running -= unit.slots
            if unit.error is not None:
                self.line(False, unit.label, 0.0, [[unit.label, 'this script failed', repr(unit.error)]])
            elif unit.label in self.modules:
                self.tests_done(unit)
                if not self.modules[unit.label]['units']:
                    self.tests_line(self.modules[unit.label])
            elif unit.label == 'ctest':
                self.ctest_done(unit)
            else:
                self.command_done(unit)


def cut(todo, times, guess):
    """[(only, without, seconds)]: one test file's tests in parts of about LONG seconds by the times of earlier runs.
    `only` names a part's tests; the last part has every test that no other one names, so none is ever left out."""
    if todo is not None and not times:
        return [(todo, None, guess)]
    known = {t: s for t, s in times.items() if todo is None or t in todo}
    total = sum(known.values())
    if total <= 1.5 * LONG or len(known) < 2:
        return [(todo, None, total or guess)]
    count = min(int(total / LONG) + 1, remembered.KEPT // 2)     # each part keeps a record of its own
    parts = [[0.0, []] for _ in range(count)]
    for test, seconds in sorted(known.items(), key=lambda kv: -kv[1]):
        part = min(parts, key=lambda p: p[0])
        part[0] += seconds
        part[1].append(test)
    parts = [p for p in parts if p[1]]
    if todo is not None:
        parts[-1][1] += [t for t in todo if t not in known]
        return [(p[1], None, p[0]) for p in parts]
    others = [t for p in parts[:-1] for t in p[1]]
    return [(p[1], None, p[0]) for p in parts[:-1]] + [(None, others, parts[-1][0])]


def run_logged(command, log, folder, env):
    """(exit code, output) of a program whose output goes to a file; one that takes too long is ended."""
    with open(log, 'wb') as out:
        process = subprocess.Popen(command, cwd=folder, env=env, stdin=subprocess.DEVNULL, stdout=out, stderr=subprocess.STDOUT)
        try:
            code = process.wait(TIMEOUT)
        except subprocess.TimeoutExpired:
            process.kill()       # its job object ends what it started
            code = 'timeout after %d s' % TIMEOUT
    return code, Path(log).read_text(encoding='utf-8', errors='replace')


def compiler_changes(after):
    """What the compiler's environment adds to this one: its variables, and its folders for PATH."""
    before = {k.upper(): v for k, v in os.environ.items()}
    path = next((v for k, v in after.items() if k.upper() == 'PATH'), '')
    have = {p.lower().rstrip('\\') for p in before.get('PATH', '').split(';')}
    return {'path': [p for p in path.split(';') if p and p.lower().rstrip('\\') not in have],
            'set': {k: v for k, v in after.items() if before.get(k.upper()) != v and k.upper() not in ('PATH', 'PSMODULEPATH')}}


def with_compiler(env, found):
    if not found:
        return env
    path = next((k for k in env if k.upper() == 'PATH'), 'PATH')
    return {**env, **found['set'], path: ';'.join([*found['path'], env.get(path, '')])}


def tail(text, rows=25):
    return '\n'.join(text.strip().splitlines()[-rows:])


def spell(seconds):
    return '%d min %02d s' % divmod(round(seconds), 60) if seconds >= 90 else '%.1f s' % seconds


def on_hidden_desktop(argv):
    """Runs this script again on the desktop nobody sees, with everything it starts; None when it is there already."""
    if os.name != 'nt' or os.environ.get('NL_HIDDEN_DESKTOP') or os.environ.get('NL_TESTS_VISIBLE_DESKTOP') == '1':
        return None
    return subprocess.call([sys.executable, '-I', '-B', str(TOOLS / 'lib' / 'hidden_desktop.py'), '--', sys.executable, '-I',
                            '-B', os.path.abspath(__file__), *argv])


def main(argv=None):
    argv = list(sys.argv[1:] if argv is None else argv)
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--root', type=Path, default=TOOLS.parent, help='the checkout to check (default: this one)')
    parser.add_argument('--base', default='origin/main', help='what the branch is compared with (default origin/main)')
    parser.add_argument('--only', nargs='+', metavar='TEST', help='these test files (names or patterns), whatever changed; with --all --ctest also of the native tests')
    parser.add_argument('--plan', action='store_true', help='say what would run and why, run nothing')
    parser.add_argument('--all', action='store_true', help='every test file (tools\\test.ps1); nothing remembered counts without --reuse')
    parser.add_argument('--ctest', metavar='PRESET', help='with --all: also every registered test of this build')
    parser.add_argument('--reuse', action='store_true', help='with --all: count remembered passes')
    parser.add_argument('--fresh', action='store_true', help='run what is remembered too')
    parser.add_argument('--jobs', type=int, help='how many at once (default: by who else uses the computer)')
    parser.add_argument('--cache', type=Path, help="where passes are kept (default: the main checkout's out/cache)")
    args = parser.parse_args(argv)
    if not args.plan:
        code = on_hidden_desktop(argv)
        if code is not None:
            return code
    began = time.monotonic()
    courtesy.step_back()
    checks = Checks(args.root, args.cache, args.reuse if args.all else not args.fresh, lambda text: print(text, flush=True))
    checks.brief = args.all
    checks.units, checks.remembered = [], []
    try:
        jobs, why = (args.jobs, 'as asked') if args.jobs else courtesy.jobs()
        changed, notes = None if args.all else {} if args.only else checks.changed(args.base), []
        if args.all and args.ctest and not args.plan:
            checks.plan_ctest(args.ctest, jobs, args.only)
        if not args.only and not args.all:
            if not changed:
                print('Nothing changed since %s.' % args.base)
                return 0
            notes.append(checks.native(changed, jobs, args.plan))
        strange = checks.unknown(args.only) if args.only else []
        if strange:
            print('FAILED: no test is named %s (names stand apart, without commas)' % ', '.join(strange))
            return 2
        left = checks.plan_tests(changed, args.only)
        if args.all:
            checks.plan_conventions()
        elif not args.only:
            checks.plan_conventions()
            notes.append('package parts without a change' if checks.plan_packages(changed) else 'package parts (none changed)')
            if checks.by_folder:
                notes.insert(0, '%d test files not run here before that name only a folder of a changed file' % checks.by_folder)
            notes.insert(0, '%d test files that neither read nor name a changed file' % (left - checks.by_folder))
            notes.append('package build and game runs (for uploads and releases)')
        notes = [n for n in notes if n]
        if args.plan:
            for path, module in sorted({**checks.modules, **checks.passed}.items()):
                state = 'remembered' if path in checks.passed else '%d part(s)' % module['units']
                print('%-12s %s  <- %s' % (state, Path(path).stem, ', '.join(module['why'][:3])))
            for unit in checks.units:
                if unit.label not in checks.modules:
                    print('%-12s %s' % ('would run', unit.label))
            print('%d at once (%s)' % (jobs, why))
            return 0
        if checks.units:
            print('%d checks, %d at once (%s)' % (len({u.label for u in checks.units}), jobs, why), flush=True)
        checks.brief = checks.brief or len(checks.modules) > SHORT
        checks.run(args.jobs)
        if checks.short and not args.all:
            print('- ok %d test files, %d tests passed%s: %s' % (
                len(checks.short), sum(s[1] for s in checks.short), ', %d skipped' % sum(s[2] for s in checks.short)
                if any(s[2] for s in checks.short) else '', ', '.join(sorted(s[0].removeprefix('test_') for s in checks.short))))
        done = [Path(p).stem for p in checks.passed]
        if done or checks.remembered:
            tests = sum(len(m['covered']) for m in checks.passed.values())
            print('- ok remembered from unchanged inputs: %s' % ', '.join(checks.remembered + (
                ['%d tests in %s' % (tests, ', '.join(done) if len(done) < 9 else '%d test files' % len(done))] if done else [])))
        if args.all:
            for module in checks.passed.values():
                checks.tests_line(module)
            skipped = checks.counted['skipped']
            print('- Python: %d tests passed in %d files' % (checks.counted['passed'], len(checks.modules) + len(checks.passed)))
            for reason, count in sorted(skipped.items(), key=lambda kv: -kv[1]):
                print('- skipped, not passed: %d tests: %s' % (count, reason))
        if notes:
            print('- not run: ' + '; '.join(notes))
        print('%s in %s' % ('FAILED: ' + ', '.join(checks.failures[:8]) if checks.failures else 'All passed', spell(time.monotonic() - began)))
        return 1 if checks.failures else 0
    finally:
        checks.memory.close()
        if not checks.failures:
            shutil.rmtree(checks.scratch, ignore_errors=True)


if __name__ == '__main__':
    sys.exit(main())
