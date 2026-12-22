"""Tests for tools/release_notes_check.py and the release steps of .github/workflows/build.yml."""

from __future__ import annotations

import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

TOOLS = Path(__file__).resolve().parent.parent
REPO = TOOLS.parent
SCRATCH = REPO / 'out' / 'tmp'  # AGENTS.md rule 9, whatever TEMP says
SCRATCH.mkdir(parents=True, exist_ok=True)
sys.path.insert(0, str(TOOLS))

import release_notes_check as rn  # noqa: E402

RUN = 'https://github.com/owner/repo/actions/runs/47054267647'


class TagAndNotesTests(unittest.TestCase):
    def setUp(self):
        scratch = tempfile.TemporaryDirectory(dir=SCRATCH)
        self.addCleanup(scratch.cleanup)
        self.dir = Path(scratch.name)

    def notes(self, tag, text):
        (self.dir / f'{tag}.md').write_text(text, encoding='utf-8')

    def test_release_and_prerelease_tags_pass(self):
        for tag in ('v1.0.4', 'v0.16.0', 'v10.20.30', 'v1.0.5-rc.1', 'v2.0.0-beta'):
            self.notes(tag, 'Notes.\n')
            self.assertEqual(rn.check(tag, self.dir), 'Notes.\n', tag)

    def test_other_tags_are_refused_before_any_file_is_read(self):
        for tag in ('', 'v1', 'v1.0', '1.0.4', 'v01.0.4', 'v1.0.4-', 'v1.0.4-rc..1', 'v1.0.4+build',
                    'v1.0.4/../x', 'v1.0.4 ', 'v$(whoami)', 'v1.0.4;rm'):
            with self.assertRaisesRegex(rn.Refused, 'not a release tag'):
                rn.check(tag, self.dir)

    def test_missing_empty_or_draft_notes_are_refused(self):
        with self.assertRaisesRegex(rn.Refused, 'no release notes'):
            rn.check('v9.9.9', self.dir)
        self.notes('v9.9.8', ' \n\n')
        with self.assertRaisesRegex(rn.Refused, 'empty'):
            rn.check('v9.9.8', self.dir)
        self.notes('v9.9.7', 'DRAFT notes\n')
        with self.assertRaisesRegex(rn.Refused, 'DRAFT'):
            rn.check('v9.9.7', self.dir)

    def test_the_body_ends_with_the_run(self):
        self.assertEqual(rn.body('Notes.\n\n', RUN),
                         'Notes.\n\nReleased by GitHub Action:\n\nLoader: ' + RUN + '\n')
        for url in ('', 'http://github.com/o/r/actions/runs/1', RUN + '\n', 'https://github.com/o/r/actions/runs/1;x'):
            with self.assertRaisesRegex(rn.Refused, 'run URL'):
                rn.body('Notes.', url)

    def test_the_tag_is_read_from_the_environment_only(self):
        env = dict(os.environ, RELEASE_TAG='v$(whoami)')
        done = subprocess.run([sys.executable, '-I', str(TOOLS / 'release_notes_check.py')], env=env,
                              capture_output=True, text=True, encoding='utf-8')
        self.assertEqual(done.returncode, 1)
        self.assertIn('not a release tag', done.stderr)


class RepositoryTests(unittest.TestCase):
    def test_every_release_notes_file_is_named_for_a_release_tag_and_passes(self):
        for path in sorted((REPO / 'docs' / 'releases').glob('*.md')):
            if path.name == 'README.md':
                continue
            rn.check(path.stem)

    def test_the_workflow_checks_before_building_and_passes_the_tag_only_through_the_environment(self):
        text = (REPO / '.github' / 'workflows' / 'build.yml').read_text(encoding='utf-8')
        build = text.split('\n  release:\n', 1)[0]
        self.assertLess(build.index('tools/release_notes_check.py'), build.index('./tools/test.ps1'))
        release = text.split('\n  release:\n', 1)[1]
        self.assertIn('--notes-file', release)
        self.assertIn('--title "Remix loader $RELEASE_TAG"', release)
        self.assertNotIn('DRAFT', text)
        for block in text.split('run: |')[1:]:
            script = block.split('\n      - ', 1)[0]
            self.assertNotIn('${{', script, 'an expression pasted into a script')


if __name__ == '__main__':
    unittest.main()
