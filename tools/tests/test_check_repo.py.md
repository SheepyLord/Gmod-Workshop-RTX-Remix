# test_check_repo.py

Unit tests for [`check_repo.py`](../check_repo.py.md). Each test builds a minimal repo in a temporary
folder under the repo's `out\tmp` that passes every rule, breaks one rule, and checks that exactly
that problem is reported: script without a `.md`, module README missing a source file, nested module
without a README, broken relative link (links in code are ignored), CHANGELOG without `Unreleased`,
folder missing from `docs/COMPONENTS.md`, `CLAUDE.md` not importing `AGENTS.md`, and an `AGENTS.md` of 15 KiB
or more.

The temporary folder is always under `out\tmp`, whatever `TEMP` says (AGENTS.md rule 9; R1-028). A
test points `tempfile` at a folder that does not exist and checks the fixture still starts there.

Run from `tools\`: `python -m unittest discover -s tests` (or `tools\test.ps1`). Scratch goes to
`out\tmp` either way.

- `test_the_stored_runtime_must_be_what_runtime_builds` (R3-014): a matching `runtime/base.json` record passes,
  also with a reworded `why`; a changed patch, a changed submodule setting or another stored `d3d9.dll` fails.
- `test_the_stored_repository_modules_must_be_what_their_sources_build` (ADR 0126): a matching
  `tools/ci/pins.json` `repository_builds` record passes, also after edits to Markdown, to a
  `not_sources` folder or to a source's line endings; a changed or renamed source file, a declared
  source that is missing, new or no longer declared, another stored copy in `files.json` and a module
  without a record fail, each naming the `repo_builds.py refresh` command.
- `test_a_tests_temporary_folders_are_not_left_to_temp` (AGENTS.md rule 9): in a `test_*.py` and in another script below a
  `tests` folder, `tempfile`'s makers without `dir=` fail with their line, also imported by name and with
  `tempfile.tempdir` set only inside a function; `dir=`, `**options`, `tempfile.tempdir` set for the file, a mention in
  a string and a tool that is no test pass.
- `test_other_checkouts_inside_are_not_this_repos_files`: a folder with its own `.git` (a worktree in
  `.claude/worktrees`) is skipped.
- `test_packages_name_no_windows_account_folder` (review finding 19): a Windows account folder in a text file under
  `packages/` fails, written with backslashes in Markdown, with doubled backslashes and in lower case in JSON, or
  with slashes in Lua, each reported with its file and line; the placeholders `NAME~1` and `me` (two comments in the
  native sources), `<account>` and `%USERNAME%`, a binary file, an `.xz` file and a placeholder outside `packages/`
  pass.
- `test_package_indexes_name_no_local_path_where_a_part_came_from` (AGENTS.md rule 10; 201 such places in 11 parts
  until 2026-12-17): in a part's `files.json` origins, a drive path as the source and as the git repository, a
  repository in lower case with a `file:` origin URL, a UNC source, a POSIX-rooted source and a bare drive each fail,
  one problem per origin naming its fields and `inputs.py origins --fix`; an index that is not JSON fails; what an
  import writes now passes (`<repo>`, `<modding>`, `<SteamLibrary>`, `<source checkout>` with an SSH origin URL,
  `%USERPROFILE%`, `<local>`, and the fixes part's relative recipe sources). It fails with the rule switched off.
- `test_no_file_names_a_windows_account_folder` (AGENTS.md rule 10): the same pattern fails in a doc and a script's
  notes outside `packages/`; `%USERPROFILE%`, `<user>`, `Someone` with punctuation after it and a one-letter name
  cut by a C escape pass.
- `test_the_account_running_the_check_is_named_nowhere`: with `_account_names` patched, the account's name as a
  word in a doc and its 8.3 form under `packages/` fail, without the problem repeating the name; longer words that
  contain the name pass.
- `test_short_and_common_account_names_are_not_looked_for`: `_account_names` drops `runneradmin`, `me`, `dev`
  and keeps a user name and a profile folder of five or more characters.
- `test_no_text_file_holds_a_steam_account_id` (the security review of 2026-12-21, ADR 0454): each form of an id
  (`userdata\<digits>` with one, two or no backslash, `[U:1:...]`, `STEAM_...`, 64 bits) fails in a doc, and one in a
  Lua file under `packages/`, naming the file and line and never the id; placeholders, shorter and longer numbers,
  test folders and `Workshop Page.txt` pass.
- `test_this_computers_steam_accounts_are_named_nowhere`: with `_steam_accounts` patched, an account's id as a bare
  number and its 64-bit id fail in a doc, in a test folder and under `packages/`, without the problem repeating them;
  longer and shorter numbers and `Workshop Page.txt` pass. `_steam_accounts` takes the folder names in a made-up
  Steam's `userdata` that are ids, and none without Steam.
