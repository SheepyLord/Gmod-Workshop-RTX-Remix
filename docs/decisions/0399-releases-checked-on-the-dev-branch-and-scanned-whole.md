# 0399: Releases checked on the dev branch and scanned whole

- Status: Accepted 2026-12-14
- Decided by: the user, 2026-12-14: "Update the procedure. In the future, we should also test our package in dev branch,
  and report if it breaks in the dev branch. The virus scan should be done to the .gma, and the unpacked gma for a
  workshop release. If for loader update, the .zip and unzipped zip should also be scanned."
- Builds on: [0309](0309-the-packages-native-modules-on-both-engine-lines.md) (the package on both engine lines and
  the branch copies), [0324](0324-wsock32-forwards-and-winmm-starts-the-loader.md) (the local antivirus check of a
  loader release).

## Context

Since ADR 0309 the package's native modules carry variants for the x86-64 branch's engine and for the default, prerelease
and dev branches' engine, and the release checks started the game on copies of the x86-64 and default branches. The dev
branch takes Garry's Mod's changes first, so a break there is the earliest warning of what the default branch will get.
The antivirus check of ADR 0324 scanned a loader release's files one by one, a zip only as an archive, and nothing of a
Workshop upload: an RTX package of 3.5 GB holds some 2,400 files, the loader DLLs, the Remix runtime and the modules
among them, which the loader writes into players' games.

## Decision

1. **Every Workshop upload** (a merge into `main` that changes the RTX package's inputs, and a content pack's upload) is
   preceded by a start of the same package in the dev branch's test copy, with the PoC's checks. A break there is
   reported to the user with its evidence before the push; the default branch's copy is then checked as well. The
   report says how old the dev copy's build is against the dev branch's current one: refreshing the copy needs a Steam
   install switched to that branch, which is the user's to do.
2. **Windows Defender checks the built `.gma` and its unpacked files** before the push. `tools/av_check.py` unpacks a
   `.gma` through `gmapack`'s checked extraction, as the loader's deployment and the game's mount read the archive, and
   scans the whole tree in one run of Defender's scanner, so thousands of files take minutes; it removes its copies
   after a clean check with `--remove-copies`. A detection holds the item and goes to the user.
3. **A loader release** has its bundle `.zip` scanned with its unzipped files (the tool unpacks a zip as a player's unzip
   does, refusing unsafe names), before the tag and after the release, and its published files are started on the
   x86-64, default and dev branches' copies, a dev break reported the same way.
4. The procedure is written in [docs/TESTING.md](../TESTING.md#before-an-upload-or-a-loader-release-the-dev-branch-and-windows-defender-2026-12-14)
   and [docs/releases/README.md](../releases/README.md); AGENTS.md rule 5 points at it.

## Consequences

- An upload takes longer: a dev-branch session and a scan of the package. Measured on 2026-12-14 with the upload of
  that day (`0.0.0-dev.20261214224300+e3f41b16`, 3,509,011,452 bytes): the `.gma` and its 2,408 unpacked files clean,
  5 min 42 s in all, of which 5 min are the wait for a cloud verdict; loader v1.1.0's zip and its 4 unzipped files
  clean the same way.
- A stale dev copy limits what the check proves; the report says so instead of hiding it.
- `av_check.py` keeps its old behaviour for loose files; archives gain an unpacked tree each, reported on its own line
  and in the JSON report's `trees`.
