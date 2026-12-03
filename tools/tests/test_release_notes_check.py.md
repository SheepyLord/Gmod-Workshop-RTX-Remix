# test_release_notes_check.py

Unit tests for [`tools/release_notes_check.py`](../release_notes_check.py.md) and for the release steps of
`.github/workflows/build.yml`.

## What it checks

- Release and prerelease tags pass.
- Every other tag is refused before any file is read: the wrong shape, leading zeros, build metadata, path
  characters, shell characters, a trailing space.
- Missing, empty or DRAFT notes are refused.
- The release body ends with "Released by GitHub Action:" and "Loader: <run URL>". A malformed run URL is refused.
- The script takes the tag from `RELEASE_TAG` and refuses a hostile one.
- Every file in `docs/releases/` other than `README.md` is named for a valid tag and passes the check.
- In `build.yml`:
  - the check runs in the build job before `tools/test.ps1`;
  - the release step uses `--notes-file` and the title `Remix loader $RELEASE_TAG`;
  - no `run:` script contains a `${{ ... }}` expression (review R19, F-01);
  - the DRAFT one-liner is gone.

## Usage

From `tools`:

```powershell
python -m unittest discover -s tests -p "test_release_notes_check.py"
```

## Side effects

Temporary notes files in a temporary folder, which `tools\test.ps1` points at `out\tmp`. They are removed after each
test. Exit code 0 when every test passes.
