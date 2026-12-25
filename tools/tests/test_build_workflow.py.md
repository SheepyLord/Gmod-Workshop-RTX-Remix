# test_build_workflow.py

Checks the test inputs and release steps of `.github/workflows/build.yml` with stand-ins for `git`, `python`
and `gh`. Some of those steps first run when someone pushes a `v*` tag. A failure there leaves a public
tag without a release.

```powershell
cd tools; python -m unittest discover -s tests -p test_build_workflow.py
```

The tests take each step's `run:` block out of the workflow file as it is written, run it (Windows PowerShell, and
PowerShell 7 where it is installed; Git for Windows' bash for the bash step, never WSL's launcher) and check how the
stand-ins were called. The stand-ins are shell functions that write each call to a file, one argument in each pair
of angle brackets, so an argument that arrives in pieces shows as pieces.

| Test | What it holds |
|---|---|
| `test_luajit_generated_table_is_present_before_the_policy_checks` | Run the stage step with a generated `jit/vmdef.lua` and with the file missing. Require the pinned build's table beside its executable and an import check from the tools folder before the full suite. |
| `test_loader_tests_fetch_only_the_two_tag_folders` | Both manual and tag builds pull just the tag textures for RTX Water and the Poolrooms remaster before running the tests. The test checks their combined stored size against a 128 KiB budget, the arguments and the failure status from Git LFS. |
| `test_the_bundle_of_a_tag_requires_a_release_build_and_a_manual_run_does_not` | The bundle step: for a pushed `v*` tag `package_loader.py` gets `--require-release` as one argument; started by hand (on a branch or on a tag) or for a pushed branch it gets none |
| `test_the_update_record_continues_the_published_one_or_is_the_first` | The signing step: the latest release's list of files decides. No record there (or no file at all): `make --first`, nothing downloaded. A record there: it is downloaded and `make --previous out/previous` follows. A latest release that cannot be read, or a record that cannot be downloaded: the step fails with "Nothing was released" and nothing is signed |
| `test_without_a_published_record_the_delivered_one_is_continued_and_older_releases_stay_known` | ADR 0398: a latest release listing no record, with the RTX package's `packages/fixes/loader/loader-update.json` and `.sig` in the checkout: both copied to `out/previous` and `make --previous out/previous`, nothing downloaded; the delivered record without its signature is not used (`--first`); a published record is still downloaded first; every folder under `tools/ci/loader-releases/` follows the history as `--known <folder>`, in name order |
| `test_a_prerelease_gets_no_record_and_a_missing_secret_stops_the_release` | A tag with a prerelease part makes no record and calls nothing; a full release without the signing secret fails before anything is called |
| `test_the_release_is_created_with_its_files_its_title_and_its_notes` | The release step: `release_notes_check.py` writes the body with the run's address, then `gh release create` gets the tag, the bundle, its symbols, the two DLL assets, the record and its signature, `--latest=false` (a person marks the release latest after the local antivirus check, ADR 0324), the title "Remix loader <tag>" and the notes file; a prerelease gets only the files that exist, `--prerelease --latest=false` |
| `test_no_splatted_variable_takes_its_value_from_an_if` | In every workflow, a variable that is splatted (`@name`) is assigned as an array (`$name = @(...)`) |

Why the last one: the first `v1.0.4` tag's build (2026-12-03) passed its whole gate on GitHub and then stopped at the
bundle. The step said `$flags = if (...) { @('--require-release') } else { @() }`; PowerShell hands a one-element
array out of an `if` as a plain string, and a splatted string is passed character by character, so the bundler got
`- - r e q u i r e ...` and refused. A manual run takes the other branch, where the value is empty, so every
rehearsal on GitHub had passed, and the local rehearsal called the bundler directly instead of through that line.

Inputs: `.github/workflows/build.yml`, the two tag folders in `packages/fixes` and their `files.json` index
(also every other workflow for the last test). Outputs: scratch under `out\tmp`,
removed afterwards. No network, no real `gh`, nothing signed: the stand-ins do nothing. Skipped where PowerShell is
missing; the bash test is skipped where Git for Windows' bash is missing. Exit status: unittest's.
