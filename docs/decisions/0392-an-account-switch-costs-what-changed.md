# 0392. An account switch costs what changed, not what is installed

- **Status** Proposed 2026-12-12, at the user's request of the same day, for the next loader release, which only the
  user starts.
- **Scope** The deployer (`loader/core/src/deploy.cpp`): how it checks the files it moves, takes back and keeps; what
  its report says a start cost (`status.json`, the loader's log, `nlctl`).

## Context

The user, 2026-12-12: "when switching Steam account with different subscription, or by some reason the program needs
validate the installed RTX enhancement, it takes a very very long time (like 1 hour) when there are a lot of
enhancement installed. Also, there is a lot of pack and unpack process which write hundreds of GBs into the disk.
Please optimize this part."

Since loader 1.0.4 the signed-in account's subscriptions decide which Workshop packages are deployed
([ADR 0313](0313-workshop-packages-follow-the-signed-in-account.md)): a package the account does not want is withdrawn
with a rollback copy (moved into `native-loader/backup/<transaction>`), as GMod's own Disable is. What each step read
and wrote, from the code of loader 1.0.5 (`deploy.cpp` as on `main` 85fa16f1):

1. **A withdrawal read every withdrawn file twice.** `check_roots` decided between moving a file aside and leaving a
   changed one in place with `unchanged(..., true)`, which always reads the file's SHA-256; then the move itself
   (`place_step`) read it again to be sure the file it moved was that one.
2. **A package wanted again was unpacked from its archive** even though its files lay in the rollback copy: the plan's
   files were `install`, whose bytes come from the package. The rollback copy, part of the generation this run made
   the previous one's previous, was then retired, and the clean-up (`collect`) read each of its files once more before
   deleting it.
3. **An update read every file it replaced twice**, as in 1 (`decide`, then `place_step`).
4. **A kept file whose time had changed was read at every start.** `decide` kept a file by its recorded size and time,
   or else by reading it; the second way kept the old record (`Act::keep` copied it, and an otherwise unchanged start
   saved nothing), so the next start read it again, and so on. A copy tool, a restore or a drive's own time keeping
   that touches the times of a large install makes every later start read all of it.

So two accounts with different packs cost, at every switch, two reads of the packs going and an unpack (a full write)
of the packs coming back, and a third read of those when their rollback copy was deleted.

## Decision

1. **The loader trusts its own files by size and time when it moves them**, as every start already does (ADR 0312's
   listing verdicts and activation's checks). A file whose size and time are the recorded ones is opened with a handle
   that shuts out writers (`fs::StableFile`, `Access::mutate`: no write sharing) and held from that check until it
   moves; the move renames that handle's file without reading it (`Run::held_moves`). This covers a withdrawal or
   removal (`check_roots`), the file an update replaces (`decide`) and a file taken back (below). A file whose size or
   time differs, or that another program holds open for writing, is read as before. After a failure in the same run,
   the undo moves the held file back through the same handle (`Run::moved_held`); crash recovery reads it, as before.
2. **A file the plan places that the rollback copy holds byte for byte comes back from there** instead of from the
   package (`take_back`): same path, same SHA-256, and its size and time as recorded, held as in 1. Only when the run
   drops the previous generation anyway (the planned set of packages differs from the current one), so no rollback
   target loses its copy. The report notes how many files and bytes came back that way.
3. **A kept file whose time alone changed is read once**, under a handle that shuts out writers so the time goes with
   the bytes read (`same_bytes_since`), and its record takes the time found: in the current generation and, for the
   same file in place, in the previous one (`refresh_times`). An otherwise unchanged start saves the journal for it and
   notes how many files took a new time.
4. **Deletion still reads first.** The clean-up reads every file before deleting it and keeps one that changed, with
   a note, as before ([AGENTS.md](../../AGENTS.md) rule 3: never destroy a file the player edited).
5. **The report says what a start cost**: `verified_bytes` (read back to check SHA-256, from `fs::hashed_bytes`) and
   `unpacked_bytes` (unpacked from packages into staging) in `status.json`'s `deployment`, the loader's log
   (`deployment.verified_bytes`, `deployment.unpacked_bytes`) and `nlctl --json`. Reading a file to hash it reads
   1 MiB at a time (64 KiB before).

Not changed: what a first install or an update unpacks (the changed files only, ADR 0312), how a private payload folder
reused by a new generation is checked (read in full: it is native code, ADR 0312), rollback and uninstall.

## Consequences

- Switching between two accounts moves files aside and back: renames, no reads of the packs, nothing unpacked. A switch
  to a third set of packs unpacks the first set again when it is wanted later: the rollback copy holds one generation.
- An edit that keeps a file's size and its time to the 100 ns is taken for the loader's file when the file is moved
  aside, replaced or taken back, as it already was by every start. Such a file goes into the rollback copy rather than
  `native-loader/backup/edits`; if that copy is ever deleted, the clean-up reads it, keeps it and says so. Before, the
  move noticed it. An edit through another name while the deployer holds a file is refused (sharing violation) instead
  of being noticed before the move.
- A large install whose file times were changed once (copied, restored) is read once, not at every start.
- The held handles are one per file moved (a pack of thousands of files holds thousands of handles during the
  transaction), released at the commit or the undo.
- Tests: `test_deploy.cpp`'s cases marked ADR 0392 (an account switch and back, a changed rollback copy, a new time read
  once, an update moving replaced files unread, an edited withdrawn file left in place, interruption and failure at
  every change of a switch back), and the two cases about an edit through another name during staging (the
  detection when the deployer cannot hold the file, and the refusal when it can).
- Measured with [`tools/qa/account_switch_bench.py`](../../tools/qa/account_switch_bench.py.md): see below.

## Measured

[`tools/qa/account_switch_bench.py`](../../tools/qa/account_switch_bench.py.md) on 2026-12-12, on one NVMe volume, while
another worktree's builds and tests ran on the machine (times are inflated; the bytes are exact). Two accounts, each
wanting 4 content packs of 1 GiB (1,024 files of 1 MiB each), so 4,096 files and 4 GiB per account. "Old" is `main`'s
`nlctl` (85fa16f1's deployer, loader 1.0.5), "new" this change. Read and written are the `nlctl` process's own I/O
counters.

| Step | Old: time, read, written | New: time, read, written |
|---|---|---|
| Install A | 30.2 s, 4,098 MB, 4,098 MB | 32.4 s, 4,098 MB, 4,098 MB |
| Switch to B, the first time (B unpacked) | 55.8 s, 12,291 MB, 4,103 MB | 34.6 s, 4,099 MB, 4,103 MB |
| Switch back to A | 50.8 s, 16,389 MB, 4,105 MB | 2.5 s, 4.6 MB, 7.5 MB |
| Switch to B again | 53.8 s, 16,389 MB, 4,105 MB | 2.7 s, 4.5 MB, 7.5 MB |
| Switch to A again | 54.8 s, 16,389 MB, 4,105 MB | 2.6 s, 4.5 MB, 7.5 MB |
| A's files given new times, start 1 | 4.8 s, 4,101 MB, 0 | 5.9 s, 4,101 MB, 1.7 MB |
| A, start 2 | 5.0 s, 4,101 MB, 0 | 0.24 s, 4.5 MB, 0 |

Every later switch of the old deployer read four times the size of the packs that change (each withdrawn file twice,
the archives of the returning packs once, the retired rollback copy once) and wrote the returning packs in full; the new
one moves the files and writes the journal. At the hundreds of gigabytes the user has installed, that is the
difference between an hour and seconds to a few minutes (one rename per file).

## Alternatives

- **Read once at the withdrawal and trust at deletion.** It halves the reads but keeps one full read of every
  withdrawn pack at every switch; the switch back still unpacks.
- **Keep the rollback copies of several generations** ("parked" packages), so a third account's switch also moves files
  back. More disk kept, and the journal's single previous generation would need a list; not needed for two accounts.
- **Parallel hashing and unpacking.** Faster on fast disks, but the reads and writes stay; removing them is the larger
  win.
