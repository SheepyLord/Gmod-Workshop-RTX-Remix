# 0417. The dev branch's test copy refreshed every day

- **Status** Accepted 2026-12-17 (the user: "Could you make sure the dev build is always up-to-date (it updates
  daily)?", then "Set it up, I'll log steamcmd in").
- **Builds on** [0399](0399-releases-checked-on-the-dev-branch-and-scanned-whole.md) (every upload started on the dev
  branch's test copy), [0308](0308-the-loader-on-the-main-branches.md) (the copies of the main branches' builds).

## Context

ADR 0399 starts every upload's package on the dev branch's test copy, the earliest warning of what the default branch
gets next. That copy was made once, on 2026-12-02, from files the user downloaded by switching their own Steam install
to the branch, and refreshing it meant the same again: the merge of 2026-12-17 was checked on a build fifteen days old,
and the one error it showed there (the RTX fixes' map lights at map start, `util.TraceHull` answering nil) could not be
placed against the branch's build of the day. The dev branch takes Garry's Mod's changes almost every day. Steam's
client keeps one install of a game, the user's own, which stays on the branch they play.

## Decision

1. **steamcmd**, Valve's console client, in a folder of its own on the overflow drive, logged in once by the user with
   an account of theirs that owns the game. The login stays in steamcmd's folder; no account name is written
   anywhere else: the refresh reads it from steamcmd's own config, and steamcmd's saved output names it `<account>`.
2. **[`tools/steam/update_branch_copy.py`](../../tools/steam/update_branch_copy.py.md) refreshes the copy**:
   `app_update 4000 -beta dev validate`, only while no game of the copy runs and while it holds the shared test lock
   (`out\r10\poc.lock`), so a test never sees its copy change. It keeps the build's depot manifests beside the copy
   (`steamapps\manifests`, for `verify_install.py` and `poc_session.py uninstall`), removes the previous build's files
   that the new build dropped while they are unchanged, and writes a record of the build (`steamapps\branch-copy.json`).
3. **A Windows scheduled task under the user's account runs it every day at 06:00**, later when the computer was off
   then, from a copy of the tool beside steamcmd, without a window. A lock taken for more than two hours skips the day.
4. The checks of ADR 0399 name the copy's build from its record instead of comparing it with the branch by hand.

## Consequences

- A dev-branch check runs on the branch's build of the day or the day before.
- When the login expires or Steam asks for a new Steam Guard code, the refresh stops with exit code 4 in its log
  (`steamapps\branch-copy.log`), and the user logs steamcmd in again.
- Each refresh downloads only the branch's changed files; `validate` reads every file of the copy once a day.
- The same tool can keep the default branch's or the x86-64 branch's copy current (`--branch public`, `x86-64`); the
  copy of the public build 27128702 and the PoC are left as they are.
