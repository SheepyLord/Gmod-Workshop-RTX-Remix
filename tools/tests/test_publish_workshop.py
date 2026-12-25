"""Tests for publish_workshop.py: skip when nothing changed, upload when the content changed, the lock
and the git hooks. gmpublish is never run: the upload step is replaced by a recorder."""
import argparse
import contextlib
import hashlib
import io
import json
import os
import posixpath
import re
import shutil
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest import mock

TOOLS = Path(__file__).resolve().parents[1]
REPO = TOOLS.parent
sys.path.insert(0, str(TOOLS))
import publish_workshop as pub  # noqa: E402

SCRATCH = REPO / 'out' / 'tmp'


def write_package(folder: Path, manifest: dict, files: dict) -> Path:
    manifest = dict(manifest, files={})
    for rel, data in files.items():
        (folder / rel).parent.mkdir(parents=True, exist_ok=True)
        (folder / rel).write_bytes(data)
        manifest['files'][rel] = {'size': len(data), 'sha256': hashlib.sha256(data).hexdigest()}
    (folder / 'native').mkdir(parents=True, exist_ok=True)
    (folder / 'native' / 'manifest.json').write_text(json.dumps(manifest), encoding='utf-8')
    return folder


def remove(folder: Path) -> None:
    """Deletes a test's folder. git keeps a repository's objects read-only, which Windows does not delete."""
    for path in folder.rglob('*'):
        if path.is_file():
            path.chmod(stat.S_IWRITE)
    shutil.rmtree(folder, ignore_errors=True)


def files_packagers_read() -> list[str]:
    """The repository files the packagers (and companion_i18n.py) import from tools/ or name
    (os.path.join(REPO, ...), REPO / ...), as repository paths (review R4)."""
    read = set()
    for builder in [*pub.BUILDERS.values(), 'tools/package_workshop.py', 'tools/companion_i18n.py']:
        text = (REPO / builder).read_text(encoding='utf-8')
        for module in re.findall(r'^(?:import|from)\s+(\w+)', text, re.M):
            if (TOOLS / f'{module}.py').is_file():
                read.add(f'tools/{module}.py')
        for parts in re.findall(r"os\.path\.join\(REPO((?:,\s*'[^']+')+)", text):
            read.add('/'.join(re.findall(r"'([^']+)'", parts)))
        for parts in re.findall(r"REPO((?:\s*/\s*'[^']+')+)", text):
            read.add('/'.join(re.findall(r"'([^']+)'", parts)))
    return sorted(rel for rel in read if not rel.startswith('out/') and (REPO / rel).is_file())


def part_folder_readme(rel: str) -> bool:
    """What NOT_IN_PACKAGE leaves out of the comparisons: packages/README.md and packages/<part>/README.md."""
    return re.fullmatch(r'packages/(?:[^/]+/)?README\.md', rel) is not None


class PublisherPreflightTests(unittest.TestCase):
    """No Steam calls: synthetic reviewed bytes, and mocked API/process boundaries."""
    def setUp(self):
        SCRATCH.mkdir(parents=True, exist_ok=True)
        self.root = Path(tempfile.mkdtemp(prefix='test-publisher-preflight-', dir=SCRATCH))
        self.game = self.root / 'game'
        self.tool = self.game / 'bin' / 'win64' / 'gmpublish.exe'
        self.tool.parent.mkdir(parents=True)
        data = bytearray(pub.COMPAT_PREFLIGHT_OFFSET + len(pub.COMPAT_PREFLIGHT_BYTES) + 32)
        data[:2] = b'MZ'
        data[pub.COMPAT_PREFLIGHT_OFFSET:pub.COMPAT_PREFLIGHT_OFFSET + len(pub.COMPAT_PREFLIGHT_BYTES)] = pub.COMPAT_PREFLIGHT_BYTES
        self.original = bytes(data)
        self.tool.write_bytes(self.original)
        self.api = self.tool.with_name('steam_api64.dll')
        self.dependency = b'MZ synthetic Steam API dependency'
        self.api.write_bytes(self.dependency)
        self.config = {'item': '123', 'gmpublish': str(self.tool)}
        self.gma = self.root / 'package.gma'
        self.log = []
        self.patches = [mock.patch.object(pub, 'REPO', self.root),
                        mock.patch.object(pub, 'COMPAT_PUBLISHER_SHA256', hashlib.sha256(self.original).hexdigest()),
                        mock.patch.object(pub, 'COMPAT_STEAM_API_SHA256', hashlib.sha256(self.dependency).hexdigest()),
                        mock.patch.object(pub, 'steam_running', return_value=True)]
        for patch in self.patches:
            patch.start()

    def tearDown(self):
        for patch in reversed(self.patches):
            patch.stop()
        shutil.rmtree(self.root)

    @staticmethod
    def done(output, returncode=0):
        return subprocess.CompletedProcess([], returncode, stdout=output, stderr='')

    def test_success_uses_original_publisher_without_probe(self):
        with mock.patch.object(pub.subprocess, 'run', return_value=self.done('Success!')) as run, \
                mock.patch.object(pub, 'steam_api_ready') as probe:
            self.assertEqual(pub.upload(self.config, self.gma, 'notes', self.log.append), 'Success!')
        probe.assert_not_called()
        self.assertEqual(run.call_args.args[0][0], str(self.tool))

    def test_exact_preflight_failure_retries_only_reviewed_copy(self):
        commands = []

        def run(command, **kwargs):
            commands.append(list(command))
            self.assertEqual(kwargs['cwd'], self.game)
            if len(commands) == 1:
                return self.done('Publisher\r\nError:\r\n\r\n' + pub.COMPAT_PREFLIGHT_ERROR.replace('\n', '\r\n'))
            copy = Path(command[0])
            self.assertTrue(copy.is_relative_to(self.root / 'out' / 'tmp'))
            patched = copy.read_bytes()
            changed = [i for i, pair in enumerate(zip(self.original, patched)) if pair[0] != pair[1]]
            self.assertEqual(changed, [pub.COMPAT_BRANCH_OFFSET])
            self.assertEqual(self.original[pub.COMPAT_BRANCH_OFFSET:pub.COMPAT_BRANCH_OFFSET + 2], b'\x75\x0c')
            self.assertEqual(patched[pub.COMPAT_BRANCH_OFFSET:pub.COMPAT_BRANCH_OFFSET + 2], b'\xeb\x0c')
            self.assertEqual(copy.with_name('steam_api64.dll').read_bytes(), self.dependency)
            return self.done('Success!')

        with mock.patch.object(pub.subprocess, 'run', side_effect=run), \
                mock.patch.object(pub, 'steam_api_ready', return_value=True) as probe:
            self.assertEqual(pub.upload(self.config, self.gma, 'notes', self.log.append), 'Success!')
        self.assertEqual(commands[0][1:], commands[1][1:])  # same item, archive and notes
        probe.assert_called_once()
        self.assertEqual(probe.call_args.args[1], self.game)
        self.assertEqual(self.tool.read_bytes(), self.original)
        self.assertEqual(self.api.read_bytes(), self.dependency)
        self.assertFalse(Path(commands[1][0]).exists())  # isolated copy cleaned after child exits

    def test_later_api_login_and_owner_failures_do_not_retry(self):
        for text in ("Couldn't initialize Steam!\nMake sure it is running and is not in compatibility/administrator mode!\nerror",
                     'You must own this item', 'Not logged in', 'Access denied'):
            with self.subTest(text=text), \
                    mock.patch.object(pub.subprocess, 'run', return_value=self.done(text)) as run, \
                    mock.patch.object(pub, 'steam_api_ready') as probe:
                with self.assertRaises(pub.PublishError):
                    pub.upload(self.config, self.gma, 'notes', self.log.append)
                self.assertEqual(run.call_count, 1)
                probe.assert_not_called()

    def test_unknown_binary_dependency_and_changed_code_fail_closed(self):
        folder = self.root / 'isolated'
        folder.mkdir()
        cases = ('publisher', 'dependency', 'code')
        for case in cases:
            with self.subTest(case=case), mock.patch.object(pub, 'steam_api_ready') as probe:
                self.tool.write_bytes(self.original)
                self.api.write_bytes(self.dependency)
                patch = mock.patch.object(pub, 'COMPAT_PREFLIGHT_BYTES', b'changed') if case == 'code' else mock.patch.object(pub, 'LOCK_WAIT', pub.LOCK_WAIT)
                if case == 'publisher': self.tool.write_bytes(self.original + b'new build')
                if case == 'dependency': self.api.write_bytes(b'MZ different dependency')
                with patch, self.assertRaisesRegex(pub.PublishError, 'fallback refused'):
                    pub.compatibility_publisher(self.tool, self.game, folder)
                probe.assert_not_called()
                self.assertFalse((folder / 'gmpublish.exe').exists())

    def test_actual_api_initialization_must_succeed(self):
        with mock.patch.object(pub.subprocess, 'run', return_value=self.done(pub.COMPAT_PREFLIGHT_ERROR)) as run, \
                mock.patch.object(pub, 'steam_api_ready', return_value=False):
            with self.assertRaisesRegex(pub.PublishError, 'initialization failed'):
                pub.upload(self.config, self.gma, 'notes', self.log.append)
            self.assertEqual(run.call_count, 1)
        self.assertEqual(self.tool.read_bytes(), self.original)

    def test_a_copy_still_held_after_a_good_upload_is_not_an_error(self):
        # Review R4: removing the temporary folder failed while the copy was still held (Windows, a
        # scanner), the error escaped upload() after a successful upload, published.json was not
        # written, and the next hook run uploaded again.
        handles = []

        def run(command, **kwargs):
            if Path(command[0]) == self.tool:
                return self.done(pub.COMPAT_PREFLIGHT_ERROR)
            handles.append(open(command[0], 'rb'))  # still open when the retry is over
            return self.done('Success!')

        try:
            with mock.patch.object(pub.subprocess, 'run', side_effect=run), \
                    mock.patch.object(pub, 'steam_api_ready', return_value=True):
                self.assertEqual(pub.upload(self.config, self.gma, 'notes', self.log.append), 'Success!')
            self.assertEqual(len(handles), 1)
            self.assertTrue(any('could not be removed' in line for line in self.log), self.log)
        finally:
            for handle in handles:
                handle.close()

    def test_failed_compatibility_upload_is_not_reported_as_success(self):
        with mock.patch.object(pub.subprocess, 'run', side_effect=[self.done(pub.COMPAT_PREFLIGHT_ERROR),
                                                                 self.done('Access denied')]) as run, \
                mock.patch.object(pub, 'steam_api_ready', return_value=True):
            with self.assertRaises(pub.PublishError):
                pub.upload(self.config, self.gma, 'notes', self.log.append)
            self.assertEqual(run.call_count, 2)

    def test_probe_is_process_local_bounded_and_hides_raw_diagnostics(self):
        with mock.patch.object(pub.subprocess, 'run', return_value=self.done('private diagnostics')) as run:
            self.assertTrue(pub.steam_api_ready(self.api, self.game))
        self.assertEqual(run.call_args.kwargs['env']['SteamAppId'], '4000')
        self.assertEqual(run.call_args.kwargs['cwd'], self.game)
        self.assertEqual(run.call_args.kwargs['timeout'], 30)
        self.assertTrue(run.call_args.kwargs['capture_output'])
        for outcome in (self.done('bad', 1), subprocess.TimeoutExpired([], 30), OSError('unavailable')):
            with self.subTest(outcome=outcome), mock.patch.object(pub.subprocess, 'run') as run:
                if isinstance(outcome, BaseException): run.side_effect = outcome
                else: run.return_value = outcome
                self.assertFalse(pub.steam_api_ready(self.api, self.game))


class BackgroundLaunchTests(unittest.TestCase):
    def test_the_background_run_shares_one_hidden_console(self):
        """Children of a console-less run each opened a window (a Windows Terminal tab that stayed)."""
        SCRATCH.mkdir(parents=True, exist_ok=True)
        state = Path(tempfile.mkdtemp(prefix='test-publish-background-', dir=SCRATCH))
        saved = pub.STATE
        pub.STATE = state
        try:
            with mock.patch.object(pub.subprocess, 'Popen') as popen, \
                    mock.patch('sys.stdout', new_callable=lambda: open(os.devnull, 'w')):
                self.assertEqual(pub.main(['--background', '--reason', 'test']), 0)
        finally:
            pub.STATE = saved
            shutil.rmtree(state, ignore_errors=True)
        flags = popen.call_args.kwargs['creationflags']
        self.assertTrue(flags & 0x08000000)       # CREATE_NO_WINDOW
        self.assertFalse(flags & 0x00000008)      # never DETACHED_PROCESS
        self.assertNotIn('--background', popen.call_args.args[0])


def nlctl_built() -> bool:
    """Whether this checkout has the nlctl.exe the combine validates with (a -SkipNative run has none)."""
    sys.path.insert(0, str(REPO / 'tools'))
    import package_workshop
    return package_workshop.find_nlctl() is not None


class PublishTests(unittest.TestCase):
    """publish() with a small repository in this one's place. It compares the checkout's commit and packaging inputs
    before and after each build and refuses when they changed, so on this checkout a commit or an edit under packages/
    while the tests ran failed whichever test was building."""
    @classmethod
    def setUpClass(cls):
        SCRATCH.mkdir(parents=True, exist_ok=True)
        cls.repo = Path(tempfile.mkdtemp(prefix='test-publish-repo-', dir=SCRATCH))
        cls.addClassCleanup(remove, cls.repo)
        cls.git('init', '-q')
        cls.commit({'packages/x.txt': 'one\n', 'docs/notes.md': 'notes\n'})

    @classmethod
    def git(cls, *args):
        subprocess.run(['git', '-c', 'user.name=t', '-c', 'user.email=t@example.invalid', *args], cwd=cls.repo,
                       capture_output=True, check=True)

    @classmethod
    def commit(cls, files):
        for rel, text in files.items():
            (cls.repo / rel).parent.mkdir(parents=True, exist_ok=True)
            (cls.repo / rel).write_text(text, encoding='utf-8', newline='\n')
        cls.git('add', '-A')
        cls.git('commit', '-q', '-m', 'inputs')

    def setUp(self):
        SCRATCH.mkdir(parents=True, exist_ok=True)
        self.root = Path(tempfile.mkdtemp(prefix='test-publish-workshop-', dir=SCRATCH))
        # Two valid packages, so the built nlctl (when present) accepts their combination.
        self.mods = write_package(self.root / 'mods', {'schema': 1, 'id': 'm', 'version': '1.0.0', 'kinds': ['root-files'],
                                                       'root_files': [{'path': 'rtx-remix/mods/m'}]},
                                  {'native/root/rtx-remix/mods/m/mod.usda': b'#usda 1.0\n'})
        self.module = write_package(self.root / 'module', {'schema': 1, 'id': 'b', 'version': '1.0.0', 'kinds': ['lua-binary-module'],
                                                           'root_files': [{'path': 'garrysmod/lua/bin/gmcl_b_win64.dll'}]},
                                    {'native/root/garrysmod/lua/bin/gmcl_b_win64.dll': b'MZ module'})
        self.config = {'item': '123', 'gmpublish': str(self.root / 'gmpublish.exe'),
                       'package': {'id': 'test-item', 'title': 'Test', 'type': 'tool', 'tags': ['build']},
                       'parts': [{'name': 'mods', 'package': str(self.mods)}, {'name': 'module', 'package': str(self.module)}]}
        self.saved_state, self.saved_upload, self.saved_entries = pub.STATE, pub.upload, pub.update_entries
        self.saved_require = pub.require_validated
        if not nlctl_built():
            pub.require_validated = lambda summary: None
        pub.STATE = self.root / 'state'
        self.uploads = []
        pub.upload = lambda config, gma, changes, log: self.uploads.append((Path(gma).name, changes)) or 'Success!'
        # The change notes' changelog (ADR 0222) is ChangeNoteTests'; here it is fixed, not this checkout's.
        self.entries = []
        pub.update_entries = lambda *args, **kwargs: self.entries

    def tearDown(self):
        pub.STATE, pub.upload, pub.update_entries = self.saved_state, self.saved_upload, self.saved_entries
        pub.require_validated = self.saved_require
        shutil.rmtree(self.root, ignore_errors=True)

    def run_publish(self, **flags):
        args = argparse.Namespace(dry_run=False, force=False, allow_dirty=True, reason='test')
        for key, value in flags.items():
            setattr(args, key, value)
        return pub.publish(self.config, args, lambda text: None, repo=self.repo)

    def test_every_repository_path_a_part_names_is_a_publish_input(self):
        # Review finding 15 (2026-11-16): fs_accel/addon, vr/addon, vr/input and third_party/openvr/LICENSE were read by
        # their parts but were no publish inputs, so a change to them alone never shipped; publish() refuses such a path.
        for rel in ('fs_accel/addon', 'vr/addon', 'vr/input', 'third_party/openvr/LICENSE'):
            self.assertIn(rel, pub.REPO_INPUTS)
        self.assertEqual(pub.uncovered_inputs(pub.load_config(pub.CONFIG)), [])
        self.config = dict(self.config, parts=[*self.config['parts'],
                                               {'name': 'docs', 'build': 'package_content', 'args': ['docs', 'out/inputs/x']}])
        self.assertEqual(pub.uncovered_inputs(self.config), ['docs'])
        with self.assertRaisesRegex(pub.PublishError, 'do not cover'):
            self.run_publish()
        self.assertEqual(self.uploads, [])

    def test_an_input_changed_during_the_build_stops_the_upload(self):
        # Review finding 29: the inputs are compared again after the build; an edit in the build's window is caught.
        real = pub.build
        def build(config, version, work, log, *args, **kwargs):
            summary = real(config, version, work, log, *args, **kwargs)
            (self.mods / 'late.txt').write_text('late', encoding='utf-8')
            return summary
        pub.build = build
        try:
            with self.assertRaisesRegex(pub.PublishError, 'changed while the package was built'):
                self.run_publish()
        finally:
            pub.build = real
        self.assertEqual(self.uploads, [])
        self.assertFalse((pub.STATE / 'published.json').exists())

    def test_a_package_nlctl_did_not_check_is_not_uploaded(self):
        # Review finding 30: without a built nlctl.exe the combine skipped the loader's check and anything went up.
        real = pub.build
        pub.require_validated = self.saved_require
        def build(config, version, work, log, *args, **kwargs):
            summary = real(config, version, work, log, *args, **kwargs)
            summary['validated_by'] = None
            return summary
        pub.build = build
        try:
            with self.assertRaisesRegex(pub.PublishError, 'nlctl'):
                self.run_publish()
        finally:
            pub.build = real
        self.assertEqual(self.uploads, [])

    def test_first_run_uploads_then_unchanged_inputs_stop_early(self):
        first = self.run_publish()
        self.assertEqual(first['result'], 'uploaded')
        self.assertEqual(len(self.uploads), 1)
        record = json.loads((pub.STATE / 'published.json').read_text(encoding='utf-8'))
        self.assertEqual((record['item'], record['digest'], record['version']), ('123', first['digest'], first['version']))
        self.assertIn(first['version'], self.uploads[0][1])  # the change notes name the version
        second = self.run_publish()
        self.assertEqual(second['result'], 'unchanged-inputs')
        self.assertEqual(len(self.uploads), 1)

    def test_changed_content_uploads_again(self):
        self.run_publish()
        write_package(self.mods, {'schema': 1, 'id': 'm', 'version': '1.0.0', 'kinds': ['root-files'],
                                  'root_files': [{'path': 'rtx-remix/mods/m'}]},
                      {'native/root/rtx-remix/mods/m/mod.usda': b'#usda 1.0\n# new\n'})
        again = self.run_publish()
        self.assertEqual(again['result'], 'uploaded')
        self.assertEqual(len(self.uploads), 2)

    def test_same_content_with_new_input_times_uploads_nothing(self):
        first = self.run_publish()
        target = self.mods / 'native/root/rtx-remix/mods/m/mod.usda'
        os.utime(target, ns=(target.stat().st_atime_ns, target.stat().st_mtime_ns + 10_000_000_000))
        again = self.run_publish()
        self.assertEqual(again['result'], 'unchanged-content')
        self.assertEqual(again['digest'], first['digest'])
        self.assertEqual(len(self.uploads), 1)
        self.assertEqual(self.run_publish()['result'], 'unchanged-inputs')  # the new fingerprint was kept

    def test_dry_run_and_force(self):
        dry = self.run_publish(dry_run=True)
        self.assertEqual(dry['result'], 'dry-run')
        self.assertEqual(self.uploads, [])
        self.assertFalse((pub.STATE / 'published.json').exists())
        self.run_publish()
        self.assertEqual(self.run_publish(force=True)['result'], 'uploaded')
        self.assertEqual(len(self.uploads), 2)

    def test_a_hold_keeps_the_item_until_it_is_released(self):
        # ADR 0362: a hold stops every upload, forced ones too; a dry run still builds; --unhold releases it.
        self.assertEqual(pub.main(['--hold', 'the user tests the field build first']), 0)
        record = json.loads((pub.STATE / pub.HOLD_FILE).read_text(encoding='utf-8'))
        self.assertEqual(record['reason'], 'the user tests the field build first')
        result = self.run_publish()
        self.assertEqual((result['result'], result['reason']), ('held', 'the user tests the field build first'))
        self.assertEqual(self.run_publish(force=True)['result'], 'held')
        self.assertEqual(self.run_publish(dry_run=True)['result'], 'dry-run')
        (pub.STATE / pub.HOLD_FILE).write_text('not json', encoding='utf-8')
        self.assertEqual(self.run_publish()['result'], 'held')  # a hold file that cannot be read still holds
        self.assertEqual(self.uploads, [])
        self.assertFalse((pub.STATE / 'published.json').exists())
        self.assertEqual(pub.main(['--unhold']), 0)
        self.assertFalse((pub.STATE / pub.HOLD_FILE).exists())
        self.assertEqual(self.run_publish()['result'], 'uploaded')
        self.assertEqual(pub.main(['--unhold']), 0)  # no hold: nothing to release, no error

    def test_only_the_newest_archive_is_kept(self):
        self.run_publish()
        self.run_publish(force=True)
        self.assertEqual(len(list(pub.STATE.glob('test-item-*.gma'))), 1)

    def test_the_change_note_carries_the_changelog(self):
        # ADR 0222: the update's changelog entries follow the version line, in full.
        self.entries = [{'heading': 'Round', 'lines': ['- The crosshair stays put', '  under frame generation.']}]
        result = self.run_publish()
        self.assertEqual((result['result'], result['notes'], len(self.uploads)), ('uploaded', 1, 1))
        note = self.uploads[0][1]
        self.assertTrue(note.startswith(result['version'] + ' from '), note)
        self.assertIn('[b]Round[/b]\n- The crosshair stays put under frame generation.', note)
        self.assertEqual(json.loads((pub.STATE / 'published.json').read_text(encoding='utf-8'))['notes'], 1)

    def test_a_long_changelog_goes_up_in_several_notes(self):
        # Steam keeps 8000 characters of a note: the rest goes up with the same archive, one note per update.
        self.entries = [{'heading': None, 'lines': [f'- Entry {i}: ' + 'word ' * 900 + 'end.']} for i in range(3)]
        result = self.run_publish()
        self.assertEqual((result['result'], result['notes']), ('uploaded', 3))
        self.assertEqual(len(self.uploads), 3)
        self.assertEqual({name for name, _ in self.uploads}, {self.uploads[0][0]})  # the same archive each time
        for index, (_, note) in enumerate(self.uploads, 1):
            self.assertLessEqual(len(note), pub.NOTE_LIMIT)
            self.assertIn(f'(changelog, part {index} of 3)', note.split('\n', 1)[0])
            self.assertIn(f'Entry {index - 1}: ', note)
        record = json.loads((pub.STATE / 'published.json').read_text(encoding='utf-8'))
        self.assertEqual((record['notes'], record['notes_posted']), (3, 3))

    def test_a_further_note_that_fails_keeps_the_upload(self):
        self.entries = [{'heading': None, 'lines': [f'- Entry {i}: ' + 'word ' * 900 + 'end.']} for i in range(3)]

        def upload(config, gma, changes, log):
            self.uploads.append((Path(gma).name, changes))
            if len(self.uploads) == 2:
                raise pub.PublishError('gmpublish failed (exit 1)')
            return 'Success!'
        pub.upload = upload
        result = self.run_publish()
        self.assertEqual(result['result'], 'uploaded')  # the item holds the new content
        self.assertEqual(len(self.uploads), 2)  # the third note is not tried after a failure
        record = json.loads((pub.STATE / 'published.json').read_text(encoding='utf-8'))
        self.assertEqual((record['digest'], record['notes'], record['notes_posted']), (result['digest'], 3, 1))

    def test_a_dry_run_shows_the_notes_and_posts_none(self):
        self.entries = [{'heading': None, 'lines': ['- One entry.']}]
        logs = []
        args = argparse.Namespace(dry_run=True, force=False, allow_dirty=True, reason='test')
        result = pub.publish(self.config, args, logs.append, repo=self.repo)
        self.assertEqual((result['result'], result['notes'], self.uploads), ('dry-run', 1, []))
        self.assertTrue(any('- One entry.' in line for line in logs), logs)

    def test_config_errors(self):
        path = self.root / 'bad.json'
        for bad, message in (({**self.config, 'item': 'abc'}, 'item id'),
                             ({**self.config, 'parts': [{'name': 'x'}]}, 'exactly one'),
                             ({**self.config, 'parts': [{'name': 'x', 'build': 'make_coffee'}]}, 'unknown builder')):
            path.write_text(json.dumps(bad), encoding='utf-8')
            with self.assertRaisesRegex(pub.PublishError, message):
                pub.load_config(path)

    def test_this_machines_gmpublish_comes_from_local_json(self):
        # ADR 0422: the PoC is the public build, so the reviewed gmpublish build is a path only this machine knows.
        path, local = self.root / 'config.json', self.root / 'local.json'
        path.write_text(json.dumps({**self.config, 'gmpublish': 'tracked.exe'}), encoding='utf-8')
        self.assertEqual(pub.load_config(path, local)['gmpublish'], 'tracked.exe')  # no local.json
        local.write_text(json.dumps({'gmpublish': 'reviewed.exe', 'item': '1'}), encoding='utf-8')
        config = pub.load_config(path, local)
        self.assertEqual((config['gmpublish'], config['item']), ('reviewed.exe', self.config['item']))
        self.assertEqual(pub.load_config(path)['gmpublish'], 'tracked.exe')  # only an upload reads it
        for bad in ('{', '[]'):
            local.write_text(bad, encoding='utf-8')
            with self.assertRaises(pub.PublishError):
                pub.load_config(path, local)

    def test_the_fingerprint_ignores_unpacked_inputs_and_the_working_folder(self):
        # A part read from out/inputs is derived from packages/ (fingerprinted by its git tree). Its
        # state there must not count: the first run after a merge fingerprinted it before unpacking
        # it, every later run after, and the two never matched (2026-10-30).
        config = {**self.config, 'parts': [*self.config['parts'],
                                           {'name': 'u', 'package': 'out/inputs/test-fingerprint/u.gma'},
                                           {'name': 'p', 'package': 'out/packages/p.gma'}]}  # relative, and it counts
        (self.repo / 'out' / 'packages').mkdir(parents=True)
        self.addCleanup(shutil.rmtree, self.repo / 'out', True)
        (self.repo / 'out' / 'packages' / 'p.gma').write_bytes(b'GMAD')
        before = pub.fingerprint(config, self.repo)
        unpacked = self.repo / 'out' / 'inputs' / 'test-fingerprint'
        unpacked.mkdir(parents=True)
        (unpacked / 'u.gma').write_bytes(b'GMAD')
        saved = os.getcwd()
        os.chdir(self.repo)  # where a path taken relative to the working folder would be found, unlike in tools/
        try:
            self.assertEqual(pub.fingerprint(config, self.repo), before)
        finally:
            os.chdir(saved)
        # An edit of a packaging input changes it, and so does the commit of that edit.
        (self.repo / 'packages' / 'x.txt').write_text('two\n', encoding='utf-8', newline='\n')
        edited = pub.fingerprint(config, self.repo)
        self.commit({})
        self.assertEqual(len({before, edited, pub.fingerprint(config, self.repo)}), 3)
        self.assertTrue(pub.unpacked_input('out/inputs/x/y'))
        self.assertTrue(pub.unpacked_input(str(REPO / 'out' / 'inputs' / 'x')))
        self.assertFalse(pub.unpacked_input('out/packages/x.gma'))
        # An absolute path elsewhere still counts.
        other = self.root / 'other.gma'
        other.write_bytes(b'one')
        with_other = {**self.config, 'parts': [{'name': 'o', 'package': str(other)}]}
        first = pub.fingerprint(with_other, self.repo)
        other.write_bytes(b'two!')
        self.assertNotEqual(pub.fingerprint(with_other, self.repo), first)

    def test_one_publish_at_a_time_and_no_lock_left_behind(self):
        # R3-005: the lock is the system's, on an open handle. A second run cannot take it, not even
        # while the first is still setting it up, and it is free again when its holder ends.
        lock = self.root / 'publish.lock'
        lock.write_text('999999', encoding='ascii')  # what an earlier version left: no matter
        first = pub.acquire_lock(lock, 0)
        self.assertIsNotNone(first)
        self.assertIsNone(pub.acquire_lock(lock, 0))  # another handle, as another run has
        pub.release_lock(first)
        held = subprocess.run([sys.executable, '-c', 'import os, sys; sys.path.insert(0, sys.argv[1]); '
                               'import publish_workshop as p; from pathlib import Path; '
                               'assert p.acquire_lock(Path(sys.argv[2]), 0); os._exit(0)', str(TOOLS), str(lock)])
        self.assertEqual(held.returncode, 0)
        again = pub.acquire_lock(lock, 0)  # that process ended without letting go
        self.assertIsNotNone(again)
        pub.release_lock(again)
        self.assertTrue(lock.exists())


class GitHubFakes:
    """gh and gmpublish replaced by recorders: one successful package run (77), its report and its .gma."""
    def setUp(self):
        SCRATCH.mkdir(parents=True, exist_ok=True)
        self.root = Path(tempfile.mkdtemp(prefix='test-publish-ci-', dir=SCRATCH))
        self.config = {'item': '123', 'gmpublish': str(self.root / 'gmpublish.exe'), 'package': {'id': 'p'}, 'parts': []}
        self.gma_bytes = b'GMAD fake package'
        self.report = {'gma': {'name': 'p-1.gma', 'bytes': len(self.gma_bytes),
                               'sha256': hashlib.sha256(self.gma_bytes).hexdigest()},
                       'binaries': 54, 'compiled': 9, 'fetched': 41, 'from_packages': 4}
        self.runs = [{'id': 77, 'run_number': 5, 'status': 'completed', 'conclusion': 'success',
                      'html_url': 'https://github.com/o/r/actions/runs/77'}]
        self.artifacts = [{'name': name, 'expired': False, 'expires_at': '2026-11-08T00:00:00Z'}
                          for name in pub.PACKAGE_ARTIFACTS]
        self.calls, self.uploads, self.entries = [], [], []
        self.patches = [mock.patch.object(pub, 'STATE', self.root / 'state'),
                        mock.patch.object(pub, 'gh', side_effect=self.fake_gh),
                        mock.patch.object(pub, 'upload', side_effect=lambda c, gma, changes, log:
                                          self.uploads.append((Path(gma).read_bytes(), changes)) or 'Success!'),
                        # The change notes' changelog (ADR 0222) is ChangeNoteTests'; fixed here.
                        mock.patch.object(pub, 'update_entries', side_effect=lambda *args, **kwargs: self.entries)]
        if not nlctl_built():
            self.patches.append(mock.patch.object(pub, 'require_validated', side_effect=lambda summary: None))
        for patch in self.patches:
            patch.start()

    def tearDown(self):
        for patch in reversed(self.patches):
            patch.stop()
        remove(self.root)

    def fake_gh(self, *args):
        self.calls.append(args)
        if args[0] == 'api' and '/artifacts' in args[1]:
            return json.dumps({'artifacts': self.artifacts})
        if args[0] == 'api':
            return json.dumps({'workflow_runs': self.runs})
        dest = Path(args[args.index('-D') + 1])
        dest.mkdir(parents=True, exist_ok=True)
        if args[args.index('-n') + 1] == 'rtx-package-report':
            (dest / 'package-report.json').write_text(json.dumps(self.report), encoding='utf-8')
            (dest / 'package-summary.json').write_text(json.dumps({'version': '1', 'digest': 'd1'}), encoding='utf-8')
        else:
            (dest / 'p-1.gma').write_bytes(self.gma_bytes)
        return ''


class FromCiTests(GitHubFakes, unittest.TestCase):
    """--from-ci (ADR 0106, 0108): the run of the commit, its artifacts checked against its report."""
    def publish(self, **flags):
        args = argparse.Namespace(**{'dry_run': False, 'force': False, 'reason': 'push abc', 'commit': 'HEAD', **flags})
        return pub.publish_from_ci(self.config, args, lambda text: None)

    def test_the_runs_package_is_checked_and_uploaded_once(self):
        result = self.publish()
        self.assertEqual(result['result'], 'uploaded')
        self.assertEqual(len(self.uploads), 1)
        data, changes = self.uploads[0]
        self.assertEqual(data, self.gma_bytes)
        self.assertIn('https://github.com/o/r/actions/runs/77', changes)
        self.assertIn(self.report['gma']['sha256'], changes)
        record = json.loads((pub.STATE / 'published.json').read_text(encoding='utf-8'))
        self.assertEqual((record['source'], record['run_id'], record['gma_sha256']),
                         ('github', 77, self.report['gma']['sha256']))
        self.assertEqual(record['commit_sha'], pub.git('rev-parse', 'HEAD'))  # in full (review R19, M1)
        self.assertEqual(self.publish()['result'], 'unchanged')  # the same run again
        self.assertEqual(len(self.uploads), 1)

    def test_a_hold_keeps_a_release_back_too(self):
        # ADR 0362: the hold stops the release upload before it waits for or downloads anything.
        (pub.STATE).mkdir(parents=True, exist_ok=True)
        (pub.STATE / pub.HOLD_FILE).write_text(json.dumps({'reason': 'field test', 'since': 'now'}), encoding='utf-8')
        self.assertEqual(self.publish()['result'], 'held')
        self.assertEqual((self.uploads, self.calls), ([], []))

    def test_a_package_that_does_not_match_its_report_is_not_uploaded(self):
        self.report['gma']['sha256'] = '0' * 64
        with self.assertRaisesRegex(pub.PublishError, 'not the package its report describes'):
            self.publish()
        self.assertEqual(self.uploads, [])
        self.assertFalse((pub.STATE / 'published.json').exists())

    def test_a_failed_or_cancelled_run_uploads_nothing_and_fails(self):
        # Review R19: a cancelled run was a success (exit 0) while a newer push's run could replace it; only
        # a person starts the workflow now (ADR 0108), and a cancelled run leaves no release to upload.
        for conclusion in ('failure', 'cancelled'):
            self.runs[0]['conclusion'] = conclusion
            with self.subTest(conclusion=conclusion), self.assertRaisesRegex(pub.PublishError, 'ended ' + conclusion):
                self.publish()
        self.assertEqual(self.uploads, [])
        self.assertFalse((pub.STATE / 'published.json').exists())

    def test_a_commit_without_a_package_run_is_an_error(self):
        # Review R19 (a miss): "no run within five minutes" was success ("no-run", exit 0), from when every
        # push started the workflow (ADR 0106). Since ADR 0108 only a person starts it: no run is a failure.
        self.runs = []
        now = [0.0]
        run = pub.wait_for_run('abc', lambda text: None, sleep=lambda s: now.__setitem__(0, now[0] + s),
                               clock=lambda: now[0])
        self.assertIsNone(run)
        self.assertGreater(now[0], pub.RUN_APPEARS)
        with mock.patch.object(pub, 'wait_for_run', return_value=None):
            with self.assertRaisesRegex(pub.PublishError, 'no run of the package workflow'):
                self.publish()
            errors = io.StringIO()
            with contextlib.redirect_stderr(errors), contextlib.redirect_stdout(io.StringIO()):
                self.assertEqual(pub.main(['--from-ci', '--commit', 'HEAD']), 1)  # the exit code a caller sees
            self.assertIn('no run of the package workflow', errors.getvalue())
        self.assertEqual(self.uploads, [])
        self.assertFalse((pub.STATE / 'published.json').exists())

    def test_a_running_build_is_waited_for(self):
        states = [{**self.runs[0], 'status': 'queued', 'conclusion': None},
                  {**self.runs[0], 'status': 'in_progress', 'conclusion': None}, self.runs[0]]
        with mock.patch.object(pub, 'package_runs', side_effect=lambda sha: [states.pop(0)]):
            run = pub.wait_for_run('abc', lambda text: None, sleep=lambda s: None)
        self.assertEqual((run['status'], run['conclusion']), ('completed', 'success'))

    def test_dry_run_downloads_and_checks_but_uploads_nothing(self):
        result = self.publish(dry_run=True)
        self.assertEqual(result['result'], 'dry-run')
        self.assertEqual(self.uploads, [])
        self.assertTrue(any(call[:2] == ('run', 'download') for call in self.calls))

    def test_a_releases_note_carries_its_changelog(self):
        # ADR 0222: a release, like a development build, posts the changelog since the item's last upload.
        self.entries = [{'heading': '0.17.0', 'lines': ['- Broken glass ignores players in noclip.']}]
        result = self.publish()
        self.assertEqual((result['result'], result['notes']), ('uploaded', 1))
        changes = self.uploads[0][1]
        self.assertIn(self.report['gma']['sha256'], changes.split('\n', 1)[0])
        self.assertIn('[b]0.17.0[/b]\n- Broken glass ignores players in noclip.', changes)
        self.assertEqual(json.loads((pub.STATE / 'published.json').read_text(encoding='utf-8'))['notes'], 1)

    def test_an_expired_or_deleted_package_is_named_and_the_last_download_kept(self):
        # ADR 0113: artifacts expire two days after their run, and a newer run deletes the older packages.
        # --from-ci then says which artifact is gone and how to get it again, instead of gh's own error, and
        # asks before it clears out/workshop/ci, which holds the last package it downloaded.
        previous = pub.STATE / 'ci' / 'package' / 'p-0.gma'
        previous.parent.mkdir(parents=True)
        previous.write_bytes(b'GMAD the last release')
        self.artifacts[1]['expired'] = True
        with self.assertRaisesRegex(pub.PublishError, r'rtx-package artifact is gone \(expired 2026-11-08.*Run workflow'):
            self.publish()
        self.artifacts = self.artifacts[:1]  # deleted: no longer listed at all
        with self.assertRaisesRegex(pub.PublishError, r'rtx-package artifact is gone \(missing or deleted\)'):
            self.publish()
        self.assertFalse(any(call[:2] == ('run', 'download') for call in self.calls))
        self.assertEqual(previous.read_bytes(), b'GMAD the last release')
        self.assertEqual(self.uploads, [])
        self.assertFalse((pub.STATE / 'published.json').exists())


class ReleaseThenHookTests(GitHubFakes, unittest.TestCase):
    """Review R19, M1: a release uploaded with --from-ci, then the hooks' runs on main. While the commit has
    the release commit's packaging inputs, a run uploads nothing and records its fingerprint; once an input
    changes, the development build uploads as before. A throwaway git repository stands in for this one;
    gh and gmpublish are recorders (GitHubFakes), the build is the real one, of PublishTests' packages."""
    def setUp(self):
        super().setUp()
        self.logs = []
        self.repo = self.root / 'repo'
        mods = write_package(self.root / 'mods', {'schema': 1, 'id': 'm', 'version': '1.0.0', 'kinds': ['root-files'],
                                                  'root_files': [{'path': 'rtx-remix/mods/m'}]},
                             {'native/root/rtx-remix/mods/m/mod.usda': b'#usda 1.0\n'})
        module = write_package(self.root / 'module', {'schema': 1, 'id': 'b', 'version': '1.0.0', 'kinds': ['lua-binary-module'],
                                                      'root_files': [{'path': 'garrysmod/lua/bin/gmcl_b_win64.dll'}]},
                               {'native/root/garrysmod/lua/bin/gmcl_b_win64.dll': b'MZ module'})
        self.config = {'item': '123', 'gmpublish': str(self.root / 'gmpublish.exe'),
                       'package': {'id': 'test-item', 'title': 'Test', 'type': 'tool', 'tags': ['build']},
                       'parts': [{'name': 'mods', 'package': str(mods)}, {'name': 'module', 'package': str(module)}]}
        subprocess.run(['git', 'init', '-q', str(self.repo)], check=True)
        self.git('config', 'user.email', 't@example.invalid')
        self.git('config', 'user.name', 't')
        self.commit('the release', {'tools/workshop.json': json.dumps(self.config, indent=1),
                                    'packages/part/a.lua': 'print("release")\n', 'docs/notes.md': 'notes\n'})
        self.release = self.git('rev-parse', 'HEAD')
        result = self.publish(commit=self.release)  # what the release's --from-ci run does
        self.assertEqual(result['result'], 'uploaded')
        self.assertEqual(len(self.uploads), 1)

    def git(self, *args):
        return subprocess.run(['git', *args], cwd=self.repo, capture_output=True, text=True, check=True).stdout.strip()

    def commit(self, message, files):
        for rel, text in files.items():
            path = self.repo / rel
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text, encoding='utf-8', newline='\n')
        self.git('add', '-A')
        self.git('commit', '-q', '-m', message)
        return self.git('rev-parse', 'HEAD')

    def publish(self, **flags):
        args = argparse.Namespace(**{'dry_run': False, 'force': False, 'reason': 'push abc', 'commit': 'HEAD', **flags})
        return pub.publish_from_ci(self.config, args, lambda text: None, repo=self.repo)

    def hook(self, **flags):
        """What a commit, merge or push of main runs: a build here (ADR 0108), never --from-ci."""
        args = argparse.Namespace(**{'dry_run': False, 'force': False, 'allow_dirty': False, 'reason': 'commit x',
                                     'commit': self.git('rev-parse', 'HEAD'), **flags})
        return pub.publish(self.config, args, self.logs.append, repo=self.repo)

    def record(self):
        return json.loads((pub.STATE / 'published.json').read_text(encoding='utf-8'))

    def assert_the_release_stays(self, result):
        self.assertEqual(result['result'], 'unchanged-inputs')
        self.assertTrue(any('holds the release built on GitHub' in line for line in self.logs), self.logs)
        self.assertEqual(len(self.uploads), 1)  # only the release
        record = self.record()
        self.assertEqual((record['source'], record['run_id'], record['commit_sha']), ('github', 77, self.release))
        self.assertEqual(record['fingerprint'], result['fingerprint'])  # recorded: the next run stops at once
        self.logs.clear()
        self.assertEqual(self.hook()['result'], 'unchanged-inputs')
        self.assertTrue(any('inputs unchanged since the last upload' in line for line in self.logs), self.logs)
        self.assertEqual(len(self.uploads), 1)

    def test_the_release_stays_at_its_own_commit(self):
        # The merge's hook run queued behind the release's upload, or the next push of that commit.
        self.assertEqual(self.record()['commit_sha'], self.release)
        self.assert_the_release_stays(self.hook())
        # --force still uploads a build made here.
        self.assertEqual(self.hook(force=True)['result'], 'uploaded')
        self.assertEqual(len(self.uploads), 2)

    def test_a_checkout_behind_the_item_uploads_nothing(self):
        # The review of 2026-12-21: the main checkout stood 235 commits behind the item, and a commit there started a run.
        self.commit('a change to a part', {'packages/part/a.lua': 'print("new")\n'})
        self.assertEqual(self.hook()['result'], 'uploaded')
        newest = self.record()
        self.git('checkout', '-q', '-b', 'stale', self.release)
        write_package(self.root / 'mods', {'schema': 1, 'id': 'm', 'version': '1.0.0', 'kinds': ['root-files'],
                                           'root_files': [{'path': 'rtx-remix/mods/m'}]},
                      {'native/root/rtx-remix/mods/m/mod.usda': b'#usda 1.0\n# what this checkout would build\n'})
        self.commit('waiting documents', {'docs/notes.md': 'old\n', 'packages/part/a.lua': 'print("old")\n'})
        with self.assertRaisesRegex(pub.PublishError, newest['commit_sha'][:8] + ', which this checkout does not contain'):
            self.hook()
        self.assertEqual((len(self.uploads), self.record()), (2, newest))
        self.assertEqual(self.hook(dry_run=True)['result'], 'dry-run')
        # Up to date again: the merge contains the upload's commit, so it goes up.
        self.git('merge', '-q', '-X', 'ours', '-m', 'up to date', newest['commit_sha'])
        self.assertEqual(self.hook()['result'], 'uploaded')
        # Another item's record, one without a commit and one this clone lacks say nothing about this checkout.
        for record in (dict(newest, item='999'), {k: v for k, v in newest.items() if k != 'commit_sha'},
                       dict(newest, commit_sha='0' * 40)):
            self.assertIsNone(pub.ahead_of_this_checkout(record, self.config, self.repo))
        self.git('checkout', '-q', self.release)
        self.assertEqual(pub.ahead_of_this_checkout(newest, self.config, self.repo), newest['commit_sha'])
        self.assertEqual(self.hook(force=True)['result'], 'uploaded')

    def test_the_release_stays_after_a_commit_that_leaves_the_packaging_inputs(self):
        self.commit('docs only', {'docs/notes.md': 'more notes\n'})  # HEAD is no longer the release's commit
        self.assert_the_release_stays(self.hook())

    def test_changed_packaging_inputs_upload_the_development_build_as_before(self):
        self.commit('a change to a part', {'packages/part/a.lua': 'print("changed")\n'})
        result = self.hook()
        self.assertEqual(result['result'], 'uploaded')
        self.assertEqual(len(self.uploads), 2)
        self.assertIn(result['version'], self.uploads[1][1])  # the change notes name the development version
        record = self.record()
        self.assertNotIn('source', record)  # a development build's record
        self.assertEqual(record['commit_sha'], self.git('rev-parse', 'HEAD'))
        self.assertEqual(self.hook()['result'], 'unchanged-inputs')
        self.assertEqual(len(self.uploads), 2)

    def test_the_release_stays_after_a_commit_of_only_the_part_folders_readmes(self):
        # ADR 0127: packages/README.md and packages/<part>/README.md are about the parts, not in them, and no
        # packager reads them. They counted as packaging inputs like every file in packages/, so a commit of
        # only those ended the hold, and the next commit, merge or push of main uploaded a development build
        # over the release.
        self.commit("the parts' notes", {'packages/README.md': 'the parts\n', 'packages/part/README.md': 'about it\n'})
        self.assertTrue(pub.same_inputs(self.release, self.repo))
        self.assert_the_release_stays(self.hook())
        # An uncommitted edit of them stops no hook's run either: it would not go into the item.
        (self.repo / 'packages' / 'part' / 'README.md').write_text('more about it\n', encoding='utf-8')
        self.logs.clear()
        self.assert_the_release_stays(self.hook())

    def test_any_other_change_in_packages_still_ends_the_hold(self):
        # Only those READMEs: a README.md deeper in a part ships with its add-on, and a part's LICENSE,
        # licenses/, index and its other files at the top go into the package too.
        for rel in ('packages/part/lua/README.md', 'packages/part/licenses/README.md', 'packages/part/LICENSE',
                    'packages/part/files.json', 'packages/part/README.txt'):
            with self.subTest(rel=rel):
                self.git('reset', '-q', '--hard', self.release)
                self.commit(f'{rel} beside the notes', {'packages/part/README.md': 'about it\n', rel: 'shipped\n'})
                self.assertFalse(pub.same_inputs(self.release, self.repo))
        result = self.hook()  # the last of them: the development build is uploaded as before
        self.assertEqual(result['result'], 'uploaded')
        self.assertEqual(len(self.uploads), 2)
        self.assertNotIn('source', self.record())
        # An uncommitted change to a file that ships still stops a hook's run before anything is built.
        deeper = self.repo / 'packages' / 'part' / 'lua' / 'README.md'
        deeper.parent.mkdir(parents=True, exist_ok=True)
        deeper.write_text('changed\n', encoding='utf-8')
        with self.assertRaisesRegex(pub.PublishError, 'uncommitted changes'):
            self.hook()
        self.assertEqual(len(self.uploads), 2)

    def test_git_reads_the_comparisons_pathspecs_by_its_own_rules(self):
        # NOT_IN_PACKAGE needs git's default pathspec rules, so the script removes the variables that change
        # them (GIT_PATHSPEC_ENV): with GIT_LITERAL_PATHSPECS the exclusions name no file and a commit of a
        # part folder's README ends the hold again; with GIT_ICASE_PATHSPECS a part's readme.md, which may
        # ship, would not count.
        probe = ('import os, sys, publish_workshop as p; from pathlib import Path; '
                 'print(p.same_inputs(sys.argv[1], Path(sys.argv[2])), [n for n in p.GIT_PATHSPEC_ENV if n in os.environ])')
        env = dict(os.environ, PYTHONPATH=str(TOOLS), **{name: '1' for name in pub.GIT_PATHSPEC_ENV})
        for rel, same in (('packages/part/README.md', True), ('packages/part/readme.md', False)):
            with self.subTest(rel=rel):
                self.git('reset', '-q', '--hard', self.release)
                self.commit(f'{rel} alone', {rel: 'about it\n'})
                done = subprocess.run([sys.executable, '-c', probe, self.release, str(self.repo)], cwd=self.repo, env=env,
                                      capture_output=True, text=True, encoding='utf-8')
                self.assertEqual(done.stdout.strip(), f'{same} []', done.stderr)
                self.assertIs(pub.same_inputs(self.release, self.repo), same)

    def test_only_a_release_record_naming_its_full_commit_and_this_configuration_counts(self):
        # A record from before R19 names the commit only as "<short sha> <subject>".
        record = self.record()
        del record['commit_sha']
        (pub.STATE / 'published.json').write_text(json.dumps(record), encoding='utf-8')
        self.assertEqual(self.hook(dry_run=True)['result'], 'dry-run')  # it would build and upload
        # Another configuration than the release commit's (--config) is not the release's either.
        record['commit_sha'] = self.release
        (pub.STATE / 'published.json').write_text(json.dumps(record), encoding='utf-8')
        self.config['package'] = {**self.config['package'], 'title': 'Another title'}
        self.assertEqual(self.hook(dry_run=True)['result'], 'dry-run')
        # A release commit this clone does not have: built here as usual.
        self.assertIsNone(pub.same_inputs('0' * 40, self.repo))
        self.assertTrue(pub.same_inputs(self.release, self.repo))
        self.assertEqual(len(self.uploads), 1)


class HookTests(unittest.TestCase):
    def setUp(self):
        SCRATCH.mkdir(parents=True, exist_ok=True)
        self.repo = Path(tempfile.mkdtemp(prefix='test-publish-hooks-', dir=SCRATCH))
        subprocess.run(['git', 'init', '-q', str(self.repo)], check=True)

    def tearDown(self):
        shutil.rmtree(self.repo, ignore_errors=True)

    def test_install_refuse_foreign_and_uninstall(self):
        hooks = pub.hooks_folder(self.repo)
        written = pub.install_hooks(False, self.repo)
        self.assertEqual(sorted(Path(p).name for p in written), ['post-checkout', 'post-commit', 'post-merge', 'pre-push'])
        for name in ('post-checkout', 'post-commit', 'post-merge', 'pre-push'):
            text = (hooks / name).read_bytes()
            self.assertIn(pub.HOOK_MARKER.encode(), text)
            self.assertNotIn(b'\r\n', text)
            # Each runs Git LFS's own step, as the hooks `git lfs install` writes would (ADR 0033).
            self.assertIn(b'git lfs ' + name.encode(), text)
        self.assertIn(b'"main"', (hooks / 'post-commit').read_bytes())
        self.assertIn(b'refs/heads/main', (hooks / 'pre-push').read_bytes())
        for name in ('post-commit', 'post-merge', 'pre-push'):
            self.assertIn(b'--commit', (hooks / name).read_bytes(), name)  # R3-004
            # ADR 0108: during development the hooks publish a build made here; GitHub builds only releases.
            self.assertNotIn(b'--from-ci', (hooks / name).read_bytes(), name)
        pub.install_hooks(False, self.repo)  # ours: replaced quietly
        (hooks / 'pre-push').write_text('#!/bin/sh\necho mine\n', encoding='utf-8')
        with self.assertRaisesRegex(pub.PublishError, 'not ours'):
            pub.install_hooks(False, self.repo)
        removed = pub.uninstall_hooks(self.repo)
        self.assertEqual(sorted(Path(p).name for p in removed), ['post-checkout', 'post-commit', 'post-merge'])
        self.assertEqual((hooks / 'pre-push').read_text(encoding='utf-8'), '#!/bin/sh\necho mine\n')
        pub.install_hooks(True, self.repo)
        self.assertIn(pub.HOOK_MARKER, (hooks / 'pre-push').read_text(encoding='utf-8'))

    def test_a_push_publishes_from_the_checkout_of_the_pushed_commit(self):
        # R3-004: a push of main from a worktree on another branch builds main's checkout, not its own.
        def git(*args, cwd=self.repo):
            return subprocess.run(['git', *args], cwd=cwd, capture_output=True, text=True, check=True).stdout.strip()
        for args in (('config', 'user.email', 't@example.invalid'), ('config', 'user.name', 't'),
                     ('commit', '-q', '--allow-empty', '-m', 'one'), ('branch', '-M', 'main')):
            git(*args)
        main_sha = git('rev-parse', 'HEAD')
        other = self.repo / 'out' / 'worktrees' / 'side'
        git('worktree', 'add', '-q', '-b', 'side', str(other))
        git('commit', '-q', '--allow-empty', '-m', 'two', cwd=other)
        side_sha = git('rev-parse', 'HEAD', cwd=other)
        same = lambda a, b: os.path.normcase(os.path.abspath(a)) == os.path.normcase(os.path.abspath(b))
        self.assertTrue(same(pub.checkout_at(main_sha, other), self.repo))
        self.assertTrue(same(pub.checkout_at(side_sha, self.repo), other))
        git('commit', '-q', '--allow-empty', '-m', 'three', cwd=other)
        self.assertIsNone(pub.checkout_at(side_sha, self.repo))  # checked out nowhere now
        git('worktree', 'remove', '--force', str(other))

    def test_a_main_behind_origin_main_starts_no_run(self):
        # The hooks are shared by every checkout, the script is not: an old checkout runs its own old one.
        stub, runs = self.repo / 'stub', self.repo / 'runs.txt'
        stub.mkdir()
        (stub / 'python').write_bytes(b'#!/bin/sh\necho run >> "$NL_RUNS"\n')
        env = dict(os.environ, PATH=str(stub) + os.pathsep + os.environ['PATH'], NL_RUNS=runs.as_posix())
        def git(*args):
            done = subprocess.run(['git', '-c', 'user.name=t', '-c', 'user.email=t@example.invalid', *args], cwd=self.repo,
                                  env=env, capture_output=True, text=True)
            self.assertEqual(done.returncode, 0, done.stderr)
            return done
        def started():
            return runs.read_text(encoding='utf-8').count('run') if runs.is_file() else 0
        git('commit', '-q', '--allow-empty', '-m', 'one')
        git('branch', '-M', 'main')
        pub.install_hooks(False, self.repo)
        git('commit', '-q', '--allow-empty', '-m', 'two')  # a clone without origin/main: as before
        self.assertEqual(started(), 1)
        git('update-ref', 'refs/remotes/origin/main', 'HEAD')
        git('commit', '-q', '--allow-empty', '-m', 'three')  # ahead of origin/main: the ordinary case
        self.assertEqual(started(), 2)
        git('reset', '-q', '--hard', 'HEAD~2')
        behind = git('commit', '-q', '--allow-empty', '-m', 'from an old checkout')
        self.assertEqual(started(), 2)
        self.assertIn('lacks commits that origin/main has', behind.stderr)
        git('merge', '-q', '--no-ff', '-m', 'up to date', 'refs/remotes/origin/main')
        self.assertEqual(started(), 3)

    def test_the_hooks_are_valid_sh(self):
        # The sh git runs hooks with: on Windows, Git for Windows' own, beside git.exe (not on the path
        # in PowerShell or cmd).
        sh = shutil.which('sh')
        git = shutil.which('git')
        if not sh and git:
            root = Path(git).resolve().parents[1]
            sh = next((str(p) for p in (root / 'bin' / 'sh.exe', root / 'usr' / 'bin' / 'sh.exe') if p.is_file()), None)
        if not sh:
            self.skipTest('no sh beside git or on the path')
        for name, text in pub.HOOKS:
            path = self.repo / (name + '.sh')
            path.write_bytes(text.encode('utf-8'))
            done = subprocess.run([sh, '-n', str(path)], capture_output=True, text=True)
            self.assertEqual(done.returncode, 0, f'{name}: {done.stderr}')

    def test_old_source_hooks_are_removed_and_only_ours(self):
        # ADR 0024 put hooks in the add-ons' repositories; since ADR 0033 the parts live in packages/,
        # and --uninstall-source-hooks takes them out again without touching anyone else's hooks.
        source = self.repo / '!add-on'
        subprocess.run(['git', 'init', '-q', str(source)], check=True)
        hooks = pub.hooks_folder(source)
        hooks.mkdir(parents=True, exist_ok=True)
        (hooks / 'post-commit').write_text(f'#!/bin/sh\n{pub.HOOK_MARKER}: a commit on main of this repository\n',
                                           encoding='utf-8')
        (hooks / 'post-merge').write_text('#!/bin/sh\necho mine\n', encoding='utf-8')
        self.assertEqual(pub.main(['--uninstall-source-hooks', str(source)]), 0)
        self.assertFalse((hooks / 'post-commit').exists())
        self.assertEqual((hooks / 'post-merge').read_text(encoding='utf-8'), '#!/bin/sh\necho mine\n')
        self.assertFalse(hasattr(pub, 'install_source_hooks'))

    def test_every_repository_file_a_packager_reads_is_a_publish_input(self):
        # Review R4: tools/companion_i18n.py (it builds the shipped i18n_data.lua), LICENSE and
        # third_party/gmod/LICENSE (shipped as notices) were not inputs, so a change to them did not
        # change the fingerprint and was never published; nor was a change to .gitattributes, which
        # sets the bytes a checkout gives /LICENSE and the guard (2026-10-31).
        def covered(rel):
            return any(rel == p or rel.startswith(p + '/') for p in pub.REPO_INPUTS)
        files = files_packagers_read()
        for rel in ('tools/companion_i18n.py', 'LICENSE', 'third_party/gmod/LICENSE'):
            self.assertIn(rel, files)  # what the review found missing is found by this scan
        self.assertEqual([rel for rel in files if not covered(rel)], [])
        self.assertIn('.gitattributes', pub.REPO_INPUTS)

    def test_no_packager_reads_a_part_folders_readme(self):
        # ADR 0127: the release hold and the check for uncommitted inputs pass over packages/README.md and
        # packages/<part>/README.md (NOT_IN_PACKAGE), and over nothing else in this repository. That is
        # right only while nothing that builds the package reads them: no part's index lists a README.md at
        # its root (tools/inputs.py keeps the name for the folder, so unpack never writes one to
        # out/inputs/<part>/), no part in workshop.json names one or a folder that holds one, and no
        # packager names one.
        import inputs  # tools/inputs.py
        self.assertIn('README.md', inputs.PART_DOCS)
        def listed(*specs):
            return {rel for rel in pub.git('ls-files', '-z', '--', *specs).split('\0') if rel}
        left_out = listed(*pub.REPO_INPUTS) - listed(*pub.SHIPPED_INPUTS)
        self.assertEqual(sorted(left_out), sorted(rel for rel in listed('packages') if part_folder_readme(rel)))
        self.assertIn('packages/README.md', left_out)
        self.assertNotIn('packages/fixes/garrysmod/garrysmod/addons/niknaks/README.md', left_out)  # it ships
        for index in sorted((REPO / 'packages').glob('*/files.json')):
            self.assertNotIn('README.md', json.loads(index.read_text(encoding='utf-8'))['files'], index)
        for part in pub.load_config(pub.CONFIG)['parts']:
            for text in [part.get('package', ''), *part.get('args', [])]:
                rel = posixpath.normpath(str(text).replace('\\', '/'))
                self.assertFalse(part_folder_readme(rel) or re.fullmatch(r'packages(?:/[^/]+)?', rel),
                                 f'part {part.get("name")}: {text}')
        self.assertEqual([rel for rel in files_packagers_read() if part_folder_readme(rel)], [])

    def test_the_package_workflow_starts_only_by_hand(self):
        # ADR 0108: the package workflow (the large .gma and every native binary) runs only when a person
        # starts it, for a release; no push, pull request, tag or schedule starts it.
        text = (REPO / '.github' / 'workflows' / 'package.yml').read_text(encoding='utf-8')
        trigger = text.split('\non:', 1)[1].split('\n\n', 1)[0]
        self.assertEqual([line.strip() for line in trigger.strip().splitlines()], ['workflow_dispatch:'])

    def test_the_loader_workflow_starts_only_for_a_release_or_by_hand(self):
        # ADR 0114 (the user, 2026-11-05): no push of a branch and no pull request starts build.yml; a v*
        # tag (the release, which its release job makes) or a person does.
        text = (REPO / '.github' / 'workflows' / 'build.yml').read_text(encoding='utf-8')
        trigger = text.split('\non:', 1)[1].split('\n\n', 1)[0]
        self.assertEqual([line.strip() for line in trigger.strip().splitlines()],
                         ['push:', "tags: ['v*']", 'workflow_dispatch:'])
        tagged_push = "github.event_name == 'push' && startsWith(github.ref, 'refs/tags/v')"
        self.assertIn('if: ' + tagged_push, text)
        self.assertIn("@('--require-release')", text)
        self.assertIn("NL_RELEASE_BUILD: ${{ " + tagged_push + " && '1' || '0' }}", text)

    def test_every_artifact_expires_after_two_days(self):
        # ADR 0113 (the user, 2026-11-05): every artifact the workflows upload, the loader's bundle included,
        # expires two days after its run; --from-ci's message names the same number (ARTIFACT_DAYS).
        found = {}
        for workflow in ('build.yml', 'package.yml'):
            lines = (REPO / '.github' / 'workflows' / workflow).read_text(encoding='utf-8').splitlines()
            for at, line in enumerate(lines):
                if 'uses: actions/upload-artifact@' not in line:
                    continue
                start = next(i for i in range(at, -1, -1) if lines[i].lstrip().startswith('- '))
                indent = len(lines[start]) - len(lines[start].lstrip())
                step = []
                for following in lines[start + 1:]:
                    if following.strip() and len(following) - len(following.lstrip()) <= indent:
                        break
                    step.append(following.strip())
                name = next(item.split(':', 1)[1].strip() for item in step if item.startswith('name:'))
                found[f'{workflow} {name}'] = [item.split(':', 1)[1].strip() for item in step
                                               if item.startswith('retention-days:')]
        self.assertLessEqual({'build.yml gmod-native-loader', 'build.yml test-evidence',
                              'package.yml rtx-package-report', 'package.yml rtx-package'}, set(found))
        self.assertEqual({key: days for key, days in found.items() if days != [str(pub.ARTIFACT_DAYS)]}, {})

    def test_the_parts_a_config_unpacks(self):
        config = {'parts': [{'name': 'a', 'build': 'package_runtime', 'args': ['--runtime', 'out/inputs/runtime/files']},
                            {'name': 'b', 'package': 'out\\inputs\\emissives\\emissives.gma'},
                            {'name': 'c', 'package': str(self.repo / 'elsewhere.gma')},
                            {'name': 'd', 'build': 'package_content', 'args': ['--addon', 'out/inputs/runtime/x']}]}
        self.assertEqual(pub.input_parts(config), ['emissives', 'runtime'])

    def test_every_part_of_the_package_is_unpacked_before_it_is_built(self):
        """A packager whose folder stands only in its own defaults works for whoever has the folder already, and stops
        the first build that starts with an empty out/inputs."""
        root = Path(pub.__file__).resolve().parents[1]
        config = json.loads((root / 'tools/workshop.json').read_text(encoding='utf-8'))
        stored = {index.parent.name for index in (root / 'packages').glob('*/files.json')}
        parts = {part['name'] for part in config['parts']}
        self.assertGreater(len(stored & parts), 10)
        self.assertEqual(sorted((stored & parts) - set(pub.input_parts(config))), [],
                         'name out/inputs/<part>/... in the args of these parts (tools/workshop.json)')

    def test_a_source_repositorys_hook_environment_does_not_redirect_git(self):
        # Git runs hooks with the hooked repository in GIT_DIR and GIT_INDEX_FILE. The script must
        # still read this repository: its shared state (where the log goes) and its own HEAD.
        source = self.repo / 'add-on'
        subprocess.run(['git', 'init', '-q', str(source)], check=True)
        env = dict(os.environ, GIT_DIR=str(source / '.git'), GIT_INDEX_FILE=str(source / '.git' / 'index'),
                   GIT_WORK_TREE=str(source), PYTHONPATH=str(TOOLS))
        probe = ('import json, os, publish_workshop as p; '
                 'print(json.dumps([str(p.STATE), p.git("rev-parse", "--show-toplevel"), '
                 '[n for n in p.GIT_LOCAL_ENV if n in os.environ]]))')
        done = subprocess.run([sys.executable, '-c', probe], cwd=source, env=env, capture_output=True, text=True,
                              encoding='utf-8', check=True)
        state, top, left = json.loads(done.stdout)
        self.assertEqual(Path(state), pub.STATE)
        self.assertEqual(Path(top).resolve(), REPO.resolve())
        self.assertEqual(left, [])


class ChangeNoteTests(unittest.TestCase):
    """ADR 0222 (the user's standard of 2026-11-14): an upload's change notes carry the update's changelog in full,
    every CHANGELOG.md entry since the item's last upload, in Steam's markup, ASCII and within Steam's limit."""
    OLD = ('# Changelog\n\nIntro text.\n\n## [Unreleased]\n\n### Round A\n- Old entry one, wrapped\n  onto a second line.\n'
           '- Old entry two.\n\n## [0.1.0]\n\n- Released entry.\n')
    NEW = ('# Changelog\n\nIntro text.\n\n## [Unreleased]\n\n### Round B (the user\'s report)\n'
           '- **New entry** with a [repo link](docs/decisions/0222-x.md), a [web link](https://example.com/a) and `code`,\n'
           '  wrapped – with “quotes” → arrows, 45° and café.\n'
           '  - A nested point.\n  - Another nested point.\n\n'
           '### Round A\n- Old entry one, wrapped\n  onto a second line.\n- Old entry two, reworded.\n\n'
           '## [0.1.0]\n\n- Released entry.\n- A released entry is not the update\'s.\n')

    def test_the_entries_the_update_added_or_reworded(self):
        entries = pub.new_entries(self.OLD, self.NEW)
        self.assertEqual([(entry['heading'], pub.entry_key(entry)[:22]) for entry in entries],
                         [("Round B (the user's report)", '- **New entry** with a'), ('Round A', '- Old entry two, rewor')])
        self.assertEqual(pub.new_entries(self.NEW, self.NEW), [])
        self.assertEqual(len(pub.new_entries('', self.NEW)), 3)  # without the old changelog: every entry

    def test_steam_markup_in_ascii(self):
        entry = pub.new_entries(self.OLD, self.NEW)[0]
        self.assertEqual(pub.entry_markup(entry),
                         '- [b]New entry[/b] with a repo link, a [url=https://example.com/a]web link[/url] and code, '
                         'wrapped - with "quotes" -> arrows, 45 deg and cafe.\n'
                         '    - A nested point.\n'
                         '    - Another nested point.')
        notes = pub.change_notes('1.0 from abc1234 Subject — done (commit abc1234)', pub.new_entries(self.OLD, self.NEW))
        self.assertEqual(len(notes), 1)
        self.assertTrue(notes[0].startswith('1.0 from abc1234 Subject  -  done (commit abc1234)\n\n'
                                            "[b]Round B (the user's report)[/b]\n- [b]New entry[/b]"), notes[0])
        self.assertIn('\n\n[b]Round A[/b]\n- Old entry two, reworded.', notes[0])
        notes[0].encode('ascii')  # gmpublish reads its command line in the ANSI code page
        self.assertEqual(pub.change_notes('1.0 from abc', []), ['1.0 from abc'])

    def test_a_long_changelog_is_split_within_the_limit_and_kept_whole(self):
        entries = [{'heading': 'H' if i < 6 else 'K', 'lines': [f'- Entry {i}: ' + 'word ' * 280 + 'end.']}
                   for i in range(12)]
        notes = pub.change_notes('2.0 from def5678 Many changes (merge def5678)', entries)
        self.assertGreater(len(notes), 1)
        joined = '\n'.join(notes)
        for index, note in enumerate(notes, 1):
            self.assertLessEqual(len(note), pub.NOTE_LIMIT)
            first = note.split('\n', 1)[0]
            self.assertTrue(first.endswith(f'(changelog, part {index} of {len(notes)})'), first)
            self.assertTrue(first.startswith('2.0 from def5678' if index == 1 else '2.0 ('), first)
        for i in range(12):
            self.assertEqual(joined.count(f'- Entry {i}: '), 1)  # every entry, once, whole
        self.assertEqual(joined.count('[b]H[/b]'), 1)
        self.assertEqual(joined.count('[b]K[/b]'), 1)
        self.assertIn('[b]K[/b]\n- Entry 6: ', joined)  # a heading stays with its first entry

    def test_an_entry_longer_than_a_note_is_cut_after_sentences(self):
        sentences = [f'Sentence {i} ' + 'x' * 380 + '.' for i in range(40)]
        notes = pub.change_notes('3.0 from abc', [{'heading': None, 'lines': ['- ' + ' '.join(sentences)]}])
        self.assertGreater(len(notes), 1)
        self.assertTrue(all(len(note) <= pub.NOTE_LIMIT for note in notes))
        joined = ' '.join(note.split('\n\n', 1)[1] for note in notes)
        for sentence in sentences:
            self.assertIn(sentence, joined)

    def test_too_many_notes_end_with_the_rest_on_github(self):
        entries = [{'heading': None, 'lines': [f'- Entry {i}: ' + 'word ' * 60]} for i in range(40)]
        notes = pub.change_notes('4.0 from abc', entries, limit=900, max_notes=3)
        self.assertEqual(len(notes), 3)
        self.assertIn(pub.CHANGELOG_URL, notes[-1])
        self.assertIn('more notes', notes[-1])

    def test_the_changelog_since_the_last_upload(self):
        SCRATCH.mkdir(parents=True, exist_ok=True)
        repo = Path(tempfile.mkdtemp(prefix='test-publish-notes-', dir=SCRATCH))
        self.addCleanup(shutil.rmtree, repo, True)

        def git(*args):
            return subprocess.run(['git', *args], cwd=repo, capture_output=True, text=True, check=True).stdout.strip()

        def commit(entries):
            text = '# Changelog\n\n## [Unreleased]\n\n' + ''.join(f'- {entry}\n' for entry in entries)
            (repo / 'CHANGELOG.md').write_text(text, encoding='utf-8', newline='\n')
            git('add', '-A')
            git('commit', '-q', '-m', 'c')
            return git('rev-parse', 'HEAD')

        git('init', '-q')
        git('config', 'user.email', 't@example.invalid')
        git('config', 'user.name', 't')
        uploaded = commit(['a'])
        commit(['b', 'a'])
        head = commit(['c', 'b', 'a'])
        config = {'item': '9'}
        keys = lambda published: [pub.entry_key(e) for e in pub.update_entries(published, config, head, repo)]
        # Every entry since the item's last upload, not only the last commit's.
        self.assertEqual(keys({'item': '9', 'commit_sha': uploaded}), ['- c', '- b'])
        # No usable record (none, another item's, a commit this clone lacks): what the commit added.
        logs = []
        self.assertEqual([pub.entry_key(e) for e in pub.update_entries({}, config, head, repo, logs.append)], ['- c'])
        self.assertEqual(keys({'item': '8', 'commit_sha': uploaded}), ['- c'])
        self.assertEqual(keys({'item': '9', 'commit_sha': 'f' * 40}), ['- c'])
        self.assertTrue(logs and 'over its parent' in logs[0], logs)


if __name__ == '__main__':
    unittest.main()
