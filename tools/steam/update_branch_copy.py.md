# update_branch_copy.py

Keeps a test copy of one of Garry's Mod's Steam branches current with steamcmd, so the checks before an upload
([ADR 0399](../../docs/decisions/0399-releases-checked-on-the-dev-branch-and-scanned-whole.md)) run on the branch's
build of the day, not on the one of the day the copy was made
([ADR 0417](../../docs/decisions/0417-the-dev-branchs-test-copy-refreshed-every-day.md)). Used for the dev branch's
copy and, since ADR 0422, for the PoC with `--branch public`; any branch name steamcmd knows works.

One refresh (`update`):

1. Skips (exit 3) while a game started from the copy runs (`gmod.exe` or `gmod_win64.exe` under its folder; a
   process list that cannot be read counts as one), then takes the shared test lock (`out\r10\poc.lock` of the
   repository's main checkout, in the format of `tools/vr_session.py`'s `ExclusiveLock`), waiting at most
   `--lock-wait` seconds, and checks for a game again. A test that holds the lock is never disturbed.
2. Runs steamcmd: `+force_install_dir <copy> +login <account> +app_update 4000 -beta <branch> validate +quit`. The
   branch is always named, `public` too: without `-beta`, steamcmd installed the branch it had used last for the
   app (dev) into a folder without an app manifest (the PoC's first switch, 2026-12-17). With
   `@NoPromptForPassword` so a login that is no longer cached fails instead of waiting for a password, in a window
   that is never shown. The account is steamcmd's own cached one (its `config\config.vdf`, `Accounts`), so no
   account name is stored anywhere else; `--account` names it when steamcmd keeps several. Run once more when
   steamcmd only updated itself (exit 7).
3. Reads `<copy>\steamapps\appmanifest_4000.acf` (build, depots, branch) and refuses a copy on another branch.
4. Copies the build's depot manifests from steamcmd's `depotcache` to `<copy>\steamapps\manifests`, for
   [`verify_install.py`](verify_install.py.md) `--manifest` and `poc_session.py uninstall --manifest`.
5. Removes the previous build's files that the new build no longer lists, each only while its bytes are still the
   previous build's (a file someone changed is kept and named). The previous build's manifests come from the last
   record, or the first time from `--previous-manifest` (a copy made by hand has no record).
6. Writes `<copy>\steamapps\branch-copy.json`: branch, build, depots, the kept manifests, the time, the previous build,
   how many files were removed. Each step is logged to `<copy>\steamapps\branch-copy.log`, steamcmd's own output to
   `branch-copy-steamcmd.log` (the account name replaced by `<account>`).

## Usage

```powershell
# once: steamcmd logged in by the user (an account that owns Garry's Mod; they type it at the Steam> prompt)
& "<overflow>\nl\steamcmd\steamcmd.exe"        # then: login <account>, the password and Steam Guard code, quit

# one refresh; the first time with the copy's current build's manifests
python -E -s tools\steam\update_branch_copy.py update --root "<overflow>\nl\gmod\GarrysMod_Dev" --branch dev `
  --steamcmd "<overflow>\nl\steamcmd\steamcmd.exe" `
  --previous-manifest <depot 4001 manifest> --previous-manifest <depot 4002 manifest>
# the PoC, on the public branch (ADR 0422), refreshed at 06:30
python -E -s tools\steam\update_branch_copy.py install-task --root "<PoC install>" --branch public `
  --steamcmd "<overflow>\nl\steamcmd\steamcmd.exe" --time 06:30

# the daily refresh: a Windows scheduled task under the user's account (only while they are logged on)
python -E -s tools\steam\update_branch_copy.py install-task --root "<overflow>\nl\gmod\GarrysMod_Dev" --branch dev `
  --steamcmd "<overflow>\nl\steamcmd\steamcmd.exe" --time 06:00
python -E -s tools\steam\update_branch_copy.py remove-task --branch dev

python -E -s tools\steam\update_branch_copy.py status --root "<overflow>\nl\gmod\GarrysMod_Dev"
```

| Option | Meaning |
|---|---|
| `--root` | The test copy (created by [`make_vanilla_copy.py`](make_vanilla_copy.py.md) or by steamcmd) |
| `--branch` | Steam's branch name, `dev` by default (`public` for the default branch) |
| `--steamcmd` | `steamcmd.exe`; its folder holds the cached login and the depot manifests |
| `--lock` | The shared test lock; by default the main checkout's `out\r10\poc.lock` (found with git) |
| `--lock-wait` | Seconds to wait for the lock, 7,200 by default; then the refresh is skipped until the next run |
| `--account` | steamcmd's cached account, when it keeps more than one |
| `--previous-manifest` | The copy's current build's depot manifests, for a copy without a record (repeatable) |
| `--no-validate` | Skip steamcmd's check of every file (faster; a file changed by hand then stays changed) |
| `--time`, `--tool-dir`, `--task-name` | `install-task`: the daily start, where the task's copy of this tool and its two modules goes (beside steamcmd by default), the task's name (`GMod RTX <branch> branch copy refresh`) |

`install-task` copies this script, [`steam_manifest.py`](steam_manifest.py.md) and [`vdf.py`](vdf.py.md) to the tool
folder and registers a daily task that runs that copy with `pythonw.exe` (no window), starts late when the computer
was off at the time, never runs twice at once and stops after four hours. Run `install-task` again after this script
changes, so the task runs the new copy.

## Exit codes

0 refreshed (or already current); 1 steamcmd failed, the copy is on another branch, or a manifest is missing; 2 bad
arguments; 3 skipped: a game of the copy runs or the lock stayed taken; 4 steamcmd has no single cached login or it
failed: the user logs it in again.

## Side effects

Writes the copy's depot files (steamcmd), its `steamapps` folder (`appmanifest_4000.acf`, `manifests`, the record and
logs), steamcmd's own folder, and for `install-task` and `remove-task` the user's Task Scheduler. Downloads the
branch's changed files from Steam. Never touches the user's own Steam client, its install or its registry.

Tested by [test_update_branch_copy.py](tests/test_update_branch_copy.py.md).
