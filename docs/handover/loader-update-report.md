# The next loader update, prepared: loader 1.1.0 (2026-12-12)

The user, 2026-12-12: "Gather and Prepare a loader update, show me what is on the list and make it to a state that
passes CI. We will switch our addon to a vanilla readable format (both the main addon and map / model enhancements),
but not deploying in this update. The loader should be ready to pick up the new version of the addon layout (while
still compatible to the old layout). When we switch to the new layout, make sure a full unpack is not required [...]
1 additional issue, when switching Steam account with different subscription, or by some reason the program needs
validate the installed RTX enhancement, it takes a very very long time (like 1 hour) when there are a lot of
enhancement installed. Also, there is a lot of pack and unpack process which write hundreds of GBs into the disk.
Please optimize this part. Don't upload to workshop or create new release. Present the final result for me to decide."

Branch `loader-update` (worktree `out/worktrees/lu`), from `main` 85fa16f1. Nothing pushed, published, tagged or
released.

## The list

| Item | Where it came from | In this update |
|---|---|---|
| The main menu's diagnostics name the default branch "main" | ROADMAP's bookmarked item (1), branch `loader-diagnostics-main` | picked (`loader/proxy/ui/mainmenu.js`, its harness) |
| The bundle README's graphics cards | bookmarked item (2), the requirements report | the minimum of ADR 0335 in `dist/README-native-loader.txt` |
| A manifest up to 4 MiB and 500,000 values | bookmarked item (3), ADR 0339, branch `loader-manifest-4mib` | picked |
| Garry's Mod under Proton | bookmarked item (4), ADR 0379, branch `proton-compat` | the loader side picked (`nl::wine`, the deployer's folder listing, kernelbase's command line, the log's Wine lines, the README's Linux section); the package side (the Model Hotloader's XPRESS decoder, rebuilt modules) left for a package update |
| Packages in the vanilla layout (`data_static/native-loader-package/<id>/`) | the user's design choice of 2026-12-11, widened today to the map and model enhancements | ADR 0391, built by a subagent on `loader-layouts` and merged (below) |
| An account switch costs what changed | the user's report today | ADR 0392 (below) |
| The version | | 1.1.0, release notes in `docs/releases/v1.1.0.md` |

Looked at and not on the list: the long-path idea of the performance rounds (`GetFileAttributesW`'s failure value read
as a link) was fixed in loader 1.0.4 (ADR 0314, item 4); the processor-set idea shipped as ADR 0316.

## An account switch costs what changed (ADR 0392)

What a switch did, read from 1.0.5's deployer (RESEARCH.md, "What an account switch cost the deployer"): every file of
a withdrawn pack was read twice (once to decide, once before the move); a pack wanted again was unpacked from its
archive although the rollback copy held its files, and that copy was then read once more and deleted; an update read
every replaced file twice; and a kept file whose time had changed was read at every start, because its record kept the
old time.

The change: the deployer moves its own files by size and time under a handle that shuts out writers, takes a file the
plan wants back from the rollback copy instead of unpacking it, reads a file whose time alone changed once and records
the new time, and no longer re-reads an unchanged package's payload folder because another package changed. It still
reads every file before deleting it and keeps one the player changed. The report gives `verified_bytes` and
`unpacked_bytes` (status.json, the loader's log, `nlctl`).

Measured with `tools/qa/account_switch_bench.py`, two accounts of 4 GiB each (4,096 files), on a PCIe 5 NVMe SSD while
other builds ran: a switch went from 51-56 s, 12-16 GB read and 4.1 GB written to 2.5-2.7 s, 4.5 MB read and 7.5 MB
written (the first switch to an account that was never installed still unpacks its packs once); a start after the
files' times changed read 4.1 GB every time before, and reads it once now, then 0.24 s. The full table is in ADR 0392.

What it gives up, on purpose: an edit that keeps a file's size and its time to the 100 ns is taken for the loader's
file when the file is moved aside, replaced or taken back, as every start already takes it. Such a file goes into the
rollback copy instead of `native-loader/backup/edits`, and its bytes are kept if that copy is deleted.

## Packages in the vanilla layout (ADR 0391)

(The layout work's results go here once it is merged.)

## Tests and CI

(The gate, the release-trust rehearsal, the bundle and the antivirus check go here.)

## What waits for the user

- The decision on this update: merge `loader-update` into `main` (the RTX package then carries the rebuilt modules
  that link `nl_core`, a Workshop upload), and a loader release (a `v1.1.0` tag, GitHub's build and the antivirus
  checks of `docs/releases/README.md`).
- GitHub's own CI run of the branch: it needs the branch pushed, which the rules leave to the user.
- Proton's package side, a package update of its own.
- For the layout switch itself, later: the in-game notice that offers the new loader, and publishing the packages in
  the vanilla layout.
