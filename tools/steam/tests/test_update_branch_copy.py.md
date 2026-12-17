# test_update_branch_copy.py

Tests for [`update_branch_copy.py`](../update_branch_copy.py.md), without Steam: a stand-in `steamcmd.py` (run with
this Python) writes the app manifest steamcmd would and prints its words; synthetic depot manifests come from
[`_fixtures.py`](_fixtures.py.md). Nothing is downloaded and no scheduled task is registered.

- steamcmd's command line: the folder chosen before the login, `-beta <branch>`, `validate`, `+quit` last,
  `@NoPromptForPassword`; no `-beta` for `public`.
- Its words: installed or already current is a success, a missing cached login is a login failure, anything else fails.
- The cached account is read from steamcmd's `config\config.vdf`; the app manifest gives build, depots and branch.
- The lock has the shared format (task, pid, token), is removed by its owner only, and a lock someone else holds
  stays theirs.
- The previous build's dropped files are removed only while their bytes are the previous build's; a changed one and
  a file the new build keeps stay.
- A first refresh with `--previous-manifest` keeps the build's manifests beside the copy, removes the dropped file,
  writes the record, releases the lock, and keeps the account name out of the steamcmd log; a second refresh of the
  same build removes nothing.
- A running game of the copy, or a lock another task holds, skips the refresh without running steamcmd (exit 3); a
  lost login and a missing cached account exit 4, a failed install 1, a copy on another branch 1.
- The scheduled task's script quotes names and asks for a late start, one instance and a daily time.

```powershell
cd tools\steam; python -m unittest discover -s tests -p test_update_branch_copy.py
```
