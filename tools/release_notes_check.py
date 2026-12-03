"""Check a release tag and its notes, and write the GitHub release body (docs/releases/README.md).

The tag comes from the environment variable RELEASE_TAG, never from the command line, so a workflow passes it
without pasting it into a script (review R19, F-01). Standard library only.
"""

from __future__ import annotations

import argparse
import os
import re
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parent.parent
NOTES = REPO / 'docs' / 'releases'
TAG = re.compile(r'v(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)\.(0|[1-9][0-9]*)(-[0-9A-Za-z]+(\.[0-9A-Za-z]+)*)?')
RUN_URL = re.compile(r'https://[A-Za-z0-9.-]+/[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+/actions/runs/[0-9]+')


class Refused(Exception):
    pass


def check(tag: str, notes_dir: Path = NOTES) -> str:
    """The notes of a valid tag, or Refused with the reason."""
    if not TAG.fullmatch(tag or ''):
        raise Refused(f'not a release tag (vMAJOR.MINOR.PATCH with an optional prerelease part): {tag!r}')
    path = notes_dir / f'{tag}.md'
    if not path.is_file():
        raise Refused(f'no release notes: docs/releases/{tag}.md')
    text = path.read_text(encoding='utf-8')
    if not text.strip():
        raise Refused(f'empty release notes: docs/releases/{tag}.md')
    if 'DRAFT' in text:
        raise Refused(f'the release notes still say DRAFT: docs/releases/{tag}.md')
    return text


def body(notes: str, run_url: str) -> str:
    """The release body: the notes, then the run that built and published it."""
    if not RUN_URL.fullmatch(run_url):
        raise Refused(f'not a workflow run URL: {run_url!r}')
    return notes.rstrip() + '\n\nReleased by GitHub Action:\n\nLoader: ' + run_url + '\n'


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('--body', type=Path, help='write the release body here')
    parser.add_argument('--run-url', default='', help='the run that publishes the release (with --body)')
    args = parser.parse_args(argv)
    tag = os.environ.get('RELEASE_TAG', '')
    try:
        notes = check(tag)
        if args.body:
            args.body.write_text(body(notes, args.run_url), encoding='utf-8', newline='\n')
    except Refused as refused:
        print(f'release notes: {refused}. Nothing was built or published.', file=sys.stderr)
        return 1
    print(f'release notes: docs/releases/{tag}.md')
    return 0


if __name__ == '__main__':
    sys.exit(main())
