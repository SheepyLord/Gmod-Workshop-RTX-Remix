"""Check build.yml's test inputs and release steps with stand-ins for git, python and gh.

Failures in steps that run only on a tag leave a public tag without a release. The tests take scripts out of
the workflow file as written, run them with functions that record how they were called, and check the calls.
"""
import json
import os
import shutil
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
WORKFLOW = ROOT / '.github' / 'workflows' / 'build.yml'
SCRATCH = ROOT / 'out' / 'tmp'
TEXTURES_STEP = 'Fetch tag textures for the loader tests'
LUA_TABLE_STEP = 'Stage LuaJIT bytecode definitions'
BUNDLE_STEP = r'End-user bundle (tools\package_loader.py)'
SIGN_STEP = 'Sign the loader update for this tag'

# The stand-ins. They write each call to the file NL_STUB_LOG names, one argument in each pair of angle brackets, so
# an argument that arrives in pieces shows as pieces. gh answers as NL_STUB_VIEW and NL_STUB_DOWNLOAD say.
PRELUDE = r'''
param([string] $Step)
$ErrorActionPreference = 'Stop'   # as GitHub runs a pwsh step
function Write-Call([string] $Name, $Arguments) {
    [IO.File]::AppendAllText($env:NL_STUB_LOG, $Name + ' ' + (($Arguments | ForEach-Object { "<$_>" }) -join ' ') + "`n")
}
function git {
    Write-Call 'GIT' $args
    $global:LASTEXITCODE = [int]$env:NL_STUB_GIT_EXIT
}
function python {
    Write-Call 'PYTHON' $args
    $global:LASTEXITCODE = 0
}
function gh {
    Write-Call 'GH' $args
    if ($args[0] -eq 'release' -and $args[1] -eq 'view') {
        if ($env:NL_STUB_VIEW -eq 'FAIL') { $global:LASTEXITCODE = 1; return }
        $global:LASTEXITCODE = 0
        if ($env:NL_STUB_VIEW) { $env:NL_STUB_VIEW -split ';' }
        return
    }
    if ($args[0] -eq 'release' -and $args[1] -eq 'download') {
        if ($env:NL_STUB_DOWNLOAD -eq 'FAIL') { $global:LASTEXITCODE = 1 } else { $global:LASTEXITCODE = 0 }
        return
    }
    $global:LASTEXITCODE = 2
}
. $Step
if ($LASTEXITCODE) { exit $LASTEXITCODE }
'''


def step_script(name):
    """The `run: |` block of the workflow step with this name, its indentation removed."""
    lines = WORKFLOW.read_text(encoding='utf-8').replace('\r\n', '\n').split('\n')
    starts = [i for i, line in enumerate(lines) if line.strip() == '- name: ' + name]
    assert len(starts) == 1, (name, starts)
    item = len(lines[starts[0]]) - len(lines[starts[0]].lstrip())
    run = None
    for i in range(starts[0] + 1, len(lines)):
        indent = len(lines[i]) - len(lines[i].lstrip())
        if lines[i].strip() and indent <= item:
            break  # the next step
        if lines[i].strip() == 'run: |':
            run = i
            break
    assert run is not None, 'the step %r has no run block' % name
    block_indent = len(lines[run + 1]) - len(lines[run + 1].lstrip())
    block = []
    for line in lines[run + 1:]:
        if line.strip() and len(line) - len(line.lstrip()) < block_indent:
            break
        block.append(line[block_indent:])
    return '\n'.join(block).rstrip() + '\n'


def shells():
    """Windows PowerShell, and PowerShell 7 where it is installed (GitHub's runner runs the steps with it)."""
    return [exe for exe in (shutil.which('powershell'), shutil.which('pwsh')) if exe]


def git_bash():
    """Git for Windows' bash, which GitHub's Windows runner uses for `shell: bash` (never WSL's launcher), or None."""
    git = shutil.which('git')
    folder = Path(git).resolve().parent if git else None
    for _ in range(4):
        if folder is None:
            return None
        if (folder / 'bin' / 'bash.exe').is_file():
            return str(folder / 'bin' / 'bash.exe')
        folder = folder.parent if folder.parent != folder else None
    return None


RELEASE_STEP = 'GitHub release with the bundle'
# The same stand-ins for the bash step: gh and python record their calls and do nothing.
BASH_PRELUDE = '''
gh() { { printf 'GH'; printf ' <%s>' "$@"; printf '\\n'; } >> "$NL_STUB_LOG"; }
python() { { printf 'PYTHON'; printf ' <%s>' "$@"; printf '\\n'; } >> "$NL_STUB_LOG"; }
source "$1"
'''


@unittest.skipUnless(os.name == 'nt' and shells(), 'needs PowerShell on Windows')
class BuildSteps(unittest.TestCase):
    def setUp(self):
        SCRATCH.mkdir(parents=True, exist_ok=True)
        tmp = tempfile.TemporaryDirectory(dir=SCRATCH)
        self.addCleanup(tmp.cleanup)
        self.path = Path(tmp.name)
        (self.path / 'prelude.ps1').write_text(PRELUDE, encoding='utf-8')

    def run_step(self, shell, name, env, files=None):
        """(exit code, the stand-ins' calls, output) of one step's script in a fresh folder, with `files` (relative
        path: bytes) in it as the checkout would have them."""
        work = self.path / 'work'
        if work.exists():
            shutil.rmtree(work)
        (work / 'dist').mkdir(parents=True)
        for relative, data in (files or {}).items():
            (work / relative).parent.mkdir(parents=True, exist_ok=True)
            (work / relative).write_bytes(data)
        (work / 'dist' / 'gmod-native-loader-9.9.9+abcdef12.zip').write_bytes(b'bundle')
        (work / 'dist' / 'gmod-native-loader-9.9.9+abcdef12-symbols.zip').write_bytes(b'symbols')
        step = self.path / 'step.ps1'
        step.write_text(step_script(name), encoding='utf-8')
        log = self.path / 'calls.log'
        log.write_text('', encoding='utf-8')
        # A Windows PowerShell started below a PowerShell 7 step inherits a module path it cannot load from: let the
        # child work out its own. Nothing of GitHub's own variables reaches the step but what the test sets.
        base = {key: value for key, value in os.environ.items()
                if key.upper() != 'PSMODULEPATH' and not key.upper().startswith(('GITHUB_', 'NL_STUB_', 'RELEASE_TAG'))}
        base.pop('NL_LOADER_UPDATE_KEY', None)
        base.pop('REPOSITORY', None)
        done = subprocess.run([shell, '-NoProfile', '-NonInteractive', '-ExecutionPolicy', 'Bypass', '-File',
                               str(self.path / 'prelude.ps1'), str(step)], cwd=work, capture_output=True, text=True,
                              timeout=120, env={**base, **env, 'NL_STUB_LOG': str(log)},
                              creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0))
        calls = [line for line in log.read_text(encoding='utf-8').split('\n') if line]
        return done.returncode, calls, done.stdout + done.stderr

    def test_luajit_generated_table_is_present_before_the_policy_checks(self):
        build, release = WORKFLOW.read_text(encoding='utf-8').split('\n  release:\n', 1)
        self.assertNotIn(LUA_TABLE_STEP, release)
        steps = ['msvcbuild.bat static', LUA_TABLE_STEP, "Push-Location -LiteralPath 'tools'",
                 "require('jit.vmdef').bcnames", './tools/test.ps1']
        offsets = [build.index(part) for part in steps]
        self.assertEqual(offsets, sorted(offsets))
        src = 'out/ci-luajit/src/jit/vmdef.lua'
        dest = self.path / 'work/out/ci-luajit/src/lua/jit/vmdef.lua'
        table = b'return {bcnames = "TEST  "}\r\n'
        for shell in shells():
            with self.subTest(shell=Path(shell).name):
                code, _, out = self.run_step(shell, LUA_TABLE_STEP, {}, {src: table})
                self.assertEqual(code, 0, out)
                self.assertEqual(dest.read_bytes(), table)
                code, _, _ = self.run_step(shell, LUA_TABLE_STEP, {})
                self.assertNotEqual(code, 0)
                self.assertFalse(dest.exists())

    def test_loader_tests_fetch_only_the_two_tag_folders(self):
        build, release = WORKFLOW.read_text(encoding='utf-8').split('\n  release:\n', 1)
        self.assertLess(build.index(TEXTURES_STEP), build.index('./tools/test.ps1'))
        self.assertNotIn(TEXTURES_STEP, release)
        self.assertNotIn('lfs: true', build)
        fixes = ROOT / 'packages/fixes'
        index = json.loads((fixes / 'files.json').read_bytes())['files']
        patterns = []
        total = 0
        for part in ('rtx_water/materials/rtx_water', 'gm_poolrooms_rtx/materials/poolrooms_rtx'):
            folder = fixes / 'garrysmod/garrysmod/addons' / part
            patterns.append(folder.relative_to(ROOT).as_posix() + '/*.vtf.xz')
            tags = list(folder.glob('*.vtf.xz'))
            self.assertTrue(tags, part)
            total += sum(index[path.with_suffix('').relative_to(fixes).as_posix()]['stored_size'] for path in tags)
        self.assertLess(total, 128 * 1024, 'review the Git LFS download budget for loader builds')
        expected = "GIT <lfs> <pull> <--include=" + ','.join(patterns) + "> <--exclude=>"
        for shell in shells():
            for result in (0, 7):
                with self.subTest(shell=Path(shell).name, result=result):
                    code, calls, out = self.run_step(shell, TEXTURES_STEP, {'NL_STUB_GIT_EXIT': str(result)})
                    self.assertEqual((code, calls), (result, [expected]), out)

    def test_the_bundle_of_a_tag_requires_a_release_build_and_a_manual_run_does_not(self):
        bundle = 'PYTHON <tools/package_loader.py> <--config> <Release> <--out> <out/dist> <--json>'
        for shell in shells():
            with self.subTest(shell=Path(shell).name):
                # A pushed release tag: one more argument, in one piece (the first v1.0.4 tag's build passed it letter
                # by letter and stopped).
                code, calls, out = self.run_step(shell, BUNDLE_STEP, {'GITHUB_EVENT_NAME': 'push', 'GITHUB_REF': 'refs/tags/v9.9.9'})
                self.assertEqual((code, calls), (0, [bundle + ' <--require-release>']), out)
                # Started by hand, on a branch or on a tag, and a pushed branch: an ordinary bundle.
                for event, ref in (('workflow_dispatch', 'refs/heads/main'), ('workflow_dispatch', 'refs/tags/v9.9.9'),
                                   ('push', 'refs/heads/main')):
                    code, calls, out = self.run_step(shell, BUNDLE_STEP, {'GITHUB_EVENT_NAME': event, 'GITHUB_REF': ref})
                    self.assertEqual((code, calls), (0, [bundle]), (event, ref, out))

    def test_the_update_record_continues_the_published_one_or_is_the_first(self):
        tag = {'RELEASE_TAG': 'v9.9.9', 'REPOSITORY': 'owner/name', 'NL_LOADER_UPDATE_KEY': 'not a key'}
        view = "GH <release> <view> <--repo> <owner/name> <--json> <assets> <--jq> <.assets[].name>"
        download = 'GH <release> <download> <--repo> <owner/name> <--pattern> <loader-update.json*> <--dir> <out/previous>'
        for shell in shells():
            with self.subTest(shell=Path(shell).name):
                def make(calls, *history):
                    line = calls[-1]
                    self.assertTrue(line.startswith('PYTHON <tools/loader_update_release.py> <make> ' + ' '.join('<%s>' % h for h in history) +
                                                    ' <--bundle> <'), line)
                    self.assertTrue(line.endswith('gmod-native-loader-9.9.9+abcdef12.zip> <--out> <dist> <--tag> <v9.9.9> '
                                                  '<--nlctl> <out/release-tools/nlctl.exe> <--require-release>'), line)
                # The latest release holds no record (v0.16.0 holds one zip): the first record, and nothing downloaded.
                code, calls, out = self.run_step(shell, SIGN_STEP, {**tag, 'NL_STUB_VIEW': 'gmod-native-loader-0.16.0+a4e7ba78.zip'})
                self.assertEqual((code, calls[:-1]), (0, [view]), out)
                make(calls, '--first')
                # A latest release without any file is the first too.
                code, calls, out = self.run_step(shell, SIGN_STEP, {**tag, 'NL_STUB_VIEW': ''})
                self.assertEqual((code, calls[:-1]), (0, [view]), out)
                make(calls, '--first')
                # The latest release holds a record: it is downloaded and continued.
                names = 'a.zip;gmod-native-loader-1.0.4-winmm.dll;loader-update.json;loader-update.json.sig'
                code, calls, out = self.run_step(shell, SIGN_STEP, {**tag, 'NL_STUB_VIEW': names})
                self.assertEqual((code, calls[:-1]), (0, [view, download]), out)
                make(calls, '--previous', 'out/previous')
                # The latest release cannot be read, or its record cannot be downloaded: nothing is signed.
                code, calls, out = self.run_step(shell, SIGN_STEP, {**tag, 'NL_STUB_VIEW': 'FAIL'})
                self.assertNotEqual(code, 0, out)
                self.assertEqual(calls, [view], out)
                self.assertIn('Nothing was released', out)
                code, calls, out = self.run_step(shell, SIGN_STEP, {**tag, 'NL_STUB_VIEW': names, 'NL_STUB_DOWNLOAD': 'FAIL'})
                self.assertNotEqual(code, 0, out)
                self.assertEqual(calls, [view, download], out)
                self.assertIn('Nothing was released', out)

    def test_without_a_published_record_the_delivered_one_is_continued_and_older_releases_stay_known(self):
        # ADR 0398: loader 1.0.5's release lists only its zip, so its record is read from the RTX package's copy, and
        # every older release's record in tools/ci/loader-releases/ is passed on, so it stays known.
        tag = {'RELEASE_TAG': 'v9.9.9', 'REPOSITORY': 'owner/name', 'NL_LOADER_UPDATE_KEY': 'not a key'}
        view = "GH <release> <view> <--repo> <owner/name> <--json> <assets> <--jq> <.assets[].name>"
        download = 'GH <release> <download> <--repo> <owner/name> <--pattern> <loader-update.json*> <--dir> <out/previous>'
        delivered = {'packages/fixes/loader/loader-update.json': b'{"delivered": 1}\n',
                     'packages/fixes/loader/loader-update.json.sig': b'{"sig": 1}\n'}
        older = {'tools/ci/loader-releases/v1.0.4/loader-update.json': b'{}', 'tools/ci/loader-releases/v1.0.4/loader-update.json.sig': b'{}',
                 'tools/ci/loader-releases/v0.9.0/loader-update.json': b'{}', 'tools/ci/loader-releases/v0.9.0/loader-update.json.sig': b'{}'}
        known = ['--known', 'tools/ci/loader-releases/v0.9.0', '--known', 'tools/ci/loader-releases/v1.0.4']
        for shell in shells():
            with self.subTest(shell=Path(shell).name):
                def make(calls, *history):
                    line = calls[-1]
                    self.assertTrue(line.startswith('PYTHON <tools/loader_update_release.py> <make> ' + ' '.join('<%s>' % h for h in history) +
                                                    ' <--bundle> <'), line)
                    self.assertTrue(line.endswith('<--require-release>'), line)
                # The latest release lists no record, the package delivers one: copied and continued, nothing downloaded.
                code, calls, out = self.run_step(shell, SIGN_STEP, {**tag, 'NL_STUB_VIEW': 'gmod-native-loader-1.0.5+9b681893.zip'},
                                                 files=delivered)
                self.assertEqual((code, calls[:-1]), (0, [view]), out)
                make(calls, '--previous', 'out/previous')
                for relative, data in delivered.items():
                    self.assertEqual((self.path / 'work' / 'out/previous' / Path(relative).name).read_bytes(), data)
                self.assertIn('continuing the one the RTX package delivers', out)
                # Without its signature the delivered record is not used: the first record, as before.
                code, calls, out = self.run_step(shell, SIGN_STEP, {**tag, 'NL_STUB_VIEW': 'a.zip'},
                                                 files={'packages/fixes/loader/loader-update.json': b'{}'})
                self.assertEqual((code, calls[:-1]), (0, [view]), out)
                make(calls, '--first')
                # A published record still comes first; older releases' records are named after the history.
                names = 'a.zip;loader-update.json;loader-update.json.sig'
                code, calls, out = self.run_step(shell, SIGN_STEP, {**tag, 'NL_STUB_VIEW': names}, files={**delivered, **older})
                self.assertEqual((code, calls[:-1]), (0, [view, download]), out)
                make(calls, '--previous', 'out/previous', *known)
                self.assertFalse((self.path / 'work' / 'out/previous').exists(), out)  # the stand-in downloads nothing
                code, calls, out = self.run_step(shell, SIGN_STEP, {**tag, 'NL_STUB_VIEW': 'a.zip'}, files=older)
                self.assertEqual((code, calls[:-1]), (0, [view]), out)
                make(calls, '--first', *known)

    def test_a_prerelease_gets_no_record_and_a_missing_secret_stops_the_release(self):
        for shell in shells():
            with self.subTest(shell=Path(shell).name):
                code, calls, out = self.run_step(shell, SIGN_STEP, {'RELEASE_TAG': 'v9.9.9-rc.1', 'REPOSITORY': 'owner/name',
                                                                   'NL_LOADER_UPDATE_KEY': 'not a key'})
                self.assertEqual((code, calls), (0, []), out)
                self.assertIn('prerelease', out)
                code, calls, out = self.run_step(shell, SIGN_STEP, {'RELEASE_TAG': 'v9.9.9', 'REPOSITORY': 'owner/name'})
                self.assertNotEqual(code, 0, out)
                self.assertEqual(calls, [], out)
                self.assertIn('Nothing was released', out)

    def release_step(self, tag, files):
        """(exit code, calls, output) of the release step's bash script with these files in dist."""
        work = self.path / 'release'
        if work.exists():
            shutil.rmtree(work)
        (work / 'dist' / 'native-loader').mkdir(parents=True)  # the checkout's own dist folder, as the job has it
        (work / 'dist' / 'README-native-loader.txt').write_text('readme', encoding='ascii')
        (work / 'dist' / 'native-loader' / 'config.json').write_text('{}', encoding='ascii')
        for name in files:
            (work / 'dist' / name).write_bytes(b'x')
        (self.path / 'prelude.sh').write_bytes(BASH_PRELUDE.encode('ascii'))
        (self.path / 'step.sh').write_bytes(step_script(RELEASE_STEP).encode('utf-8'))
        log = self.path / 'calls.log'
        log.write_text('', encoding='utf-8')
        env = {key: value for key, value in os.environ.items() if not key.upper().startswith(('GITHUB_', 'NL_STUB_', 'RELEASE_TAG'))}
        env.update(RELEASE_TAG=tag, REPOSITORY='owner/name', RUN_URL='https://github.com/owner/name/actions/runs/1',
                   RUNNER_TEMP=(self.path / 'runner').as_posix(), NL_STUB_LOG=log.as_posix(), GH_TOKEN='not a token')
        done = subprocess.run([git_bash(), '--noprofile', '--norc', '-e', '-o', 'pipefail', (self.path / 'prelude.sh').as_posix(),
                               (self.path / 'step.sh').as_posix()], cwd=work, capture_output=True, text=True, timeout=120,
                              env=env, creationflags=getattr(subprocess, 'CREATE_NO_WINDOW', 0))
        calls = [line for line in log.read_text(encoding='utf-8').split('\n') if line]
        return done.returncode, calls, done.stdout + done.stderr

    @unittest.skipUnless(git_bash(), "needs Git for Windows' bash")
    def test_the_release_is_created_with_its_files_its_title_and_its_notes(self):
        body = (self.path / 'runner').as_posix() + '/release-notes.md'
        notes = 'PYTHON <-I> <tools/release_notes_check.py> <--body> <%s> <--run-url> <https://github.com/owner/name/actions/runs/1>' % body
        tail = ' <--repo> <owner/name> <--title> <Remix loader %s> <--notes-file> <' + body + '>'
        bundle = ['gmod-native-loader-9.9.9+abcdef12.zip', 'gmod-native-loader-9.9.9+abcdef12-symbols.zip']
        update = ['gmod-native-loader-9.9.9-winmm.dll', 'gmod-native-loader-9.9.9-wsock32.dll', 'loader-update.json',
                  'loader-update.json.sig']

        def created(calls, tag, kind, names):
            self.assertEqual(calls[0], notes)
            line = calls[1]
            head = 'GH <release> <create> <%s> ' % tag
            self.assertTrue(line.startswith(head) and line.endswith(' ' + kind + tail % tag), line)
            given = line[len(head):-len(' ' + kind + tail % tag)]
            self.assertEqual(sorted(given[1:-1].split('> <')), sorted('dist/' + name for name in names), line)

        # A full release: the bundle, its symbols, the two DLL assets, the record and its signature, not yet the latest:
        # a person marks it once the local antivirus check has passed its published files (ADR 0324).
        code, calls, out = self.release_step('v9.9.9', bundle + update)
        self.assertEqual((code, len(calls)), (0, 2), out)
        created(calls, 'v9.9.9', '<--latest=false>', bundle + update)
        # A prerelease: no record was made, the patterns without a file vanish, and it is never the latest.
        code, calls, out = self.release_step('v9.9.9-rc.1', bundle)
        self.assertEqual((code, len(calls)), (0, 2), out)
        created(calls, 'v9.9.9-rc.1', '<--prerelease> <--latest=false>', bundle)

    def test_no_splatted_variable_takes_its_value_from_an_if(self):
        # The cause, for every workflow: `$x = if (...) { @('one') }` makes $x a string, and `@x` then passes its
        # letters. A splatted variable is assigned as an array (`$x = @(...)`), on a line of its own.
        import re
        for workflow in sorted(WORKFLOW.parent.glob('*.yml')):
            text = workflow.read_text(encoding='utf-8')
            for name in sorted(set(re.findall(r'(?<![\w\'"$])@([A-Za-z_]\w*)\b(?!\()', text)) - {'v'}):
                assigned = re.findall(r'\$' + re.escape(name) + r'\s*=\s*([^\n]*)', text)
                if not assigned:
                    continue  # not a PowerShell variable of this file (an action's version, an address)
                for value in assigned:
                    self.assertTrue(value.lstrip().startswith('@('), '%s: $%s = %s' % (workflow.name, name, value.strip()[:80]))


if __name__ == '__main__':
    unittest.main()
