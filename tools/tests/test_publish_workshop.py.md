# test_publish_workshop.py

Unit tests for [`publish_workshop.py`](../publish_workshop.py.md).

- They build two small, valid packages under `out\tmp`, and point the state folder there too.
- The upload step is replaced by a recorder, so `gmpublish` never runs and nothing reaches the
  Workshop.
- The hook tests use a throwaway `git init` repository under `out\tmp`, and so do the tests of a build here (`PublishTests`,
  one for the class): `publish()` compares the checkout's commit and packaging inputs before and after a build, so on this
  checkout a commit or an edit under `packages/` while the tests ran failed whichever test was building (2026-12-21).
- Publisher preflight tests use synthetic bytes with the reviewed instruction window, mocked real
  API initialization and mocked child processes. They never initialize Steam or run an upload.

```powershell
cd tools; python -m unittest tests.test_publish_workshop
```

| Test | Checks |
|---|---|
| the background run shares one hidden console | `--background` relaunches without that flag, with `CREATE_NO_WINDOW` and never `DETACHED_PROCESS` |
| every repository path a part names is a publish input | review finding 15 (2026-11-16): the four paths that were missing are in `REPO_INPUTS`; `uncovered_inputs` of the real configuration is empty; a part naming `docs` is uncovered and stops `publish()` before any upload |
| an input changed during the build stops the upload | finding 29: a build that edits a part's folder makes `publish()` raise with nothing recorded or uploaded |
| a package nlctl did not check is not uploaded | finding 30: a build whose summary has no `validated_by` is refused before the upload (both test classes relax this only where no `nlctl.exe` is built, a `-SkipNative` run) |
| first run uploads, then unchanged inputs stop early | one upload; `published.json`; the change notes name the version; the second run uploads nothing |
| changed content uploads again | a changed file in a part uploads a new version |
| same content with new input times uploads nothing | a rebuild with the same digest is `unchanged-content` and keeps the new fingerprint |
| dry run and force | a dry run uploads and records nothing; `--force` uploads although nothing changed |
| a hold keeps the item until it is released | ADR 0362: `main(['--hold', reason])` writes `hold.json`; a run, a `--force` run and a run with an unreadable hold file are `held` with nothing uploaded or recorded; a dry run still builds; `--unhold` deletes the file and the next run uploads; `--unhold` without a hold exits 0 |
| only the newest archive is kept | |
| the change note carries the changelog | ADR 0222: the update's entries follow the version line in Steam's markup; `published.json` records `notes` (in these tests the changelog is fixed, `update_entries` replaced; `ChangeNoteTests` read real ones) |
| a long changelog goes up in several notes | three notes, each within `NOTE_LIMIT` and labelled `part N of 3`, each uploaded with the same archive; `notes` and `notes_posted` recorded |
| a further note that fails keeps the upload | the upload still counts (`uploaded`, the new digest recorded), no note is tried after the failed one, `notes_posted` is 1 |
| a dry run shows the notes and posts none | the log holds the note; nothing is uploaded |
| `ChangeNoteTests` (ADR 0222) | `new_entries`: added and reworded entries of `[Unreleased]` with their `###` headings, in order, never a released section's; `entry_markup` and `change_notes`: wrapped lines joined, nested bullets kept, bold, web links as `[url]`, repository links as their text, code marks dropped, dashes, quotes, arrows, degrees and accents in ASCII; no entries leave the header alone; a long changelog is split within the limit with every entry once and whole and each heading with its first entry; an entry longer than a note is cut after sentences and nothing is lost; more than `MAX_NOTES` notes end with the CHANGELOG URL; `update_entries` in a throwaway repository: every entry since the record's commit, and without a usable record (none, another item's, a commit the clone lacks) what the commit added over its parent, with a log line |
| config errors | a bad item id, a part with neither or both sources, an unknown builder |
| this machine's gmpublish comes from local.json | ADR 0422: `load_config(path, local)` takes `gmpublish` (and nothing else) from a `local.json`, only when given one (an upload); a malformed or non-object file is refused |
| the fingerprint ignores unpacked inputs and the working folder | a part read from `out/inputs` does not change the fingerprint when its file appears there, nor does any relative path when the script runs from another folder; an absolute path elsewhere does, and so do an edit of a packaging input and its commit |
| one publish at a time and no lock left behind | R3-005: a second handle cannot take the lock; once released it can; a process that ends holding it leaves it free; the file stays |
| a push publishes from the checkout of the pushed commit | R3-004: in a repository with a worktree on another branch, `checkout_at` finds each commit in the checkout that has it, and nothing for a commit checked out nowhere |
| install, refuse foreign and uninstall | all four hooks (`post-commit`, `post-merge`, `post-checkout`, `pre-push`) carry the marker and LF line endings and run Git LFS's step of the same name; post-commit, post-merge and pre-push run the publisher with `--commit`, never `--from-ci` (ADR 0108); a foreign hook is refused unless forced; uninstall removes only ours |
| `FromCiTests` (R16, ADR 0106, 0108; `gh` and the upload replaced by recorders, `GitHubFakes`) | a release's note carries its changelog after the line naming the run and SHA-256 (ADR 0222); the run's package is downloaded, checked against its report and uploaded once, the change note names the run and the SHA-256, `published.json` records the run and the full commit SHA (`commit_sha`), the same run again is `unchanged`; a `.gma` that does not match its report uploads nothing; a failed and a cancelled run upload nothing and fail (review R19); a commit without a package run waits five minutes, uploads nothing and fails, and `main` exits 1 with the reason on stderr (review R19: it was `no-run`, exit 0); a queued, then running build is waited for; a dry run downloads and checks but uploads nothing; an expired or deleted `rtx-package` artifact (ADR 0113) is named, nothing is downloaded or uploaded, and the last download in `out\workshop\ci` stays; a hold (ADR 0362) returns `held` before any `gh` call or upload |
| `ReleaseThenHookTests` (review R19, M1; a throwaway git repository, `GitHubFakes`, the real build) | after a release uploaded with `--from-ci`, the hook's run (`publish`) at the release's own commit, and after a commit that touches only docs, uploads nothing, says why, keeps the release's record and records the fingerprint, so the next run stops at "inputs unchanged"; `--force` still uploads; after a commit that changes a packaging input the development build is uploaded as before and recorded with its `commit_sha`; a release record without `commit_sha` (before R19) or a configuration other than the release commit's is not taken for the release; `same_inputs` says `None` for a commit the clone lacks. ADR 0127: after a commit of only `packages/README.md` and `packages/part/README.md` the release stays, and an uncommitted edit of them neither stops the run nor ends the hold; a `README.md` deeper in the part or below its `licenses/`, its `LICENSE`, `files.json` or `README.txt` beside them still ends the hold (the development build uploads), and an uncommitted change to such a file still stops the run; with `GIT_LITERAL_PATHSPECS`, `GIT_GLOB_PATHSPECS`, `GIT_NOGLOB_PATHSPECS` and `GIT_ICASE_PATHSPECS` set, a run of the script still leaves the part folder's `README.md` out, counts a part's `readme.md`, and has removed those variables |
| the hooks are valid sh | `sh -n` accepts every hook, with the `sh` git runs hooks with: on the path, or Git for Windows' own beside `git.exe` (`bin\sh.exe`, `usr\bin\sh.exe`); skipped only without either |
| a source repository's hook environment does not redirect git | the script run as a hook would run it, with `GIT_DIR`, `GIT_INDEX_FILE` and `GIT_WORK_TREE` naming another repository: its shared state and `git rev-parse --show-toplevel` are still this repository's, and no repository-local git variable is left |
| old source hooks are removed and only ours | `--uninstall-source-hooks` removes a marked `post-commit` that ADR 0024 put in an add-on's repository and leaves a foreign `post-merge`; `install_source_hooks` is gone (ADR 0033) |
| the parts a config unpacks | `input_parts()`: the `packages/` parts that `out/inputs/<part>/...` paths name, with either slash, and nothing for paths elsewhere |
| every repository file a packager reads is a publish input | review R4: the modules the packagers (and `companion_i18n.py`) import from `tools/` and the repository files they name (`os.path.join(REPO, ...)`, `REPO / ...`) are all under `REPO_INPUTS`, including `tools/companion_i18n.py`, `LICENSE` and `third_party/gmod/LICENSE`; `.gitattributes` is an input |
| no packager reads a part folder's README | ADR 0127, in this repository: `README.md` is one of `inputs.PART_DOCS`; the exclusions (`SHIPPED_INPUTS` against `REPO_INPUTS`, by `git ls-files`) leave out exactly `packages/README.md` and the tracked `packages/<part>/README.md`, not a deeper one such as niknaks' README; no part's `files.json` lists a `README.md` at its root; no part in `workshop.json` names one, `packages/` or a whole part folder; no file the packagers name (the scan above) is one |
| the package workflow starts only by hand | ADR 0108: `.github/workflows/package.yml`'s only trigger is `workflow_dispatch` |
| the loader workflow starts only for a release or by hand | ADR 0114: `.github/workflows/build.yml`'s triggers are a pushed `v*` tag and `workflow_dispatch` (no branch push, no pull request), and only a tag's run makes a release |
| every artifact expires after two days | ADR 0113: every `actions/upload-artifact` step in `build.yml` and `package.yml` (at least the loader's bundle, `test-evidence`, `rtx-package-report` and `rtx-package`) has `retention-days` equal to `ARTIFACT_DAYS` (2) |
| a copy still held after a good upload is not an error | review R4: the fallback copy is still open when the retry succeeds, so its folder cannot be removed; `upload()` returns the success and logs the folder left in `out/tmp` |
| normal publisher success | runs the original executable once, without a compatibility probe or copy |
| exact stale-process error | retries from a temporary copy; only the reviewed conditional-branch opcode changes; same item, archive, notes and game working directory; dependency bytes stay exact; originals remain unchanged and temporary copies are removed |
| later initialization/login/owner failures | never trigger the early-process fallback |
| unreviewed executable/API or mismatched code window | fail closed before the probe or copied executable can run |
| unsuccessful real initialization or fallback upload | remains a failure; never claims publication |
| initialization probe | app ID is process-local, timeout is bounded, raw diagnostic output is captured, and errors/timeouts refuse fallback |

Exit 0 when every test passes.

The loader workflow check requires both the release trust flag and the release job to select a pushed version tag. A manual run of a tag uses development trust.

The workflow test also checks that a tagged bundle invokes the packager's `--require-release` identity check.
