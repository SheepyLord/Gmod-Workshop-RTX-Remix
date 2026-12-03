# release_notes_check.py

Checks a loader release's tag and its notes, and writes the body of its GitHub release. `.github/workflows/build.yml`
runs it twice:

- in the build job, before anything is built;
- in the release job, to write the body.

It follows [docs/releases/README.md](../docs/releases/README.md).

## Usage

```powershell
$env:RELEASE_TAG = 'v1.0.4'
python tools\release_notes_check.py                       # check only
python tools\release_notes_check.py --body out\notes.md --run-url https://github.com/<owner>/<repo>/actions/runs/<id>
```

The tag is read from the environment variable `RELEASE_TAG` only, never from the command line. The workflow passes
the tag name to a shell only through an environment variable (review R19, F-01).

## What it checks

- **The tag:** `vMAJOR.MINOR.PATCH` (no leading zeros), with an optional prerelease part made of dot-separated
  letters and digits (`v1.0.5-rc.1`). Nothing else passes, so the file name below cannot leave `docs/releases`.
- **The notes:** `docs/releases/<tag>.md` exists, is not empty, and does not contain `DRAFT`.
- **The run URL** (with `--body`): it has the shape `https://<host>/<owner>/<repo>/actions/runs/<number>`.

## Output

With `--body`, it writes the release body:

1. the notes;
2. a blank line;
3. `Released by GitHub Action:`;
4. a blank line;
5. `Loader: <run URL>`.

The Workshop item's line is the user's to add on the release page.

## Exit codes

- `0`: the tag and notes pass, and the body is written if `--body` was asked for.
- `1`: refused. One line on stderr gives the reason.

## Side effects

None, except the file named by `--body`. Standard library only.

## Tests

[`tools/tests/test_release_notes_check.py`](tests/test_release_notes_check.py.md).
