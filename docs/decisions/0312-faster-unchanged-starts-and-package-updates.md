# 0312. Faster unchanged starts and package updates

- **Status** Accepted, 2026-12-02. The user approved the designs with “With Codex, please built all items recorded in the loader-next-designs.md”.
- This record replaces proposed ADR 0244 on the local `loader-speedup` branch. That proposal was never accepted. This decision refines the private payload policy in [ADR 0007](0007-transactional-deployment.md) and preserves the activation checks in [ADR 0014](0014-r1-hardening.md).

## Context

The field installation had 16,446 deployed files. Checking them at startup took 2.2–2.6 seconds. Updating the package took 12.1–18.6 seconds, including the extraction of runtime files whose contents often stayed the same. The prototype measured both workloads before the exact-directory, timestamp and shared-file checks in this record. [Design 2 and prototype references](../handover/loader-next-designs.md#2-faster-starts-and-updates)

## Decision

1. An unchanged start takes one snapshot per ordinary root folder and drops the snapshots before a write. Absent or ambiguous names, private files and an incomplete listing use direct queries. The cache admits at most 1,024 entries per directory, 32,768 entries overall, 2,048 directory slots and 2 MiB of name characters measured as UTF-16. The entry and slot limits also bound index overhead. A rejected listing is discarded and the first fallback is logged. Private inventory verification streams entries and stops at the first unexpected name, type, duplicate or reparse point. Explicit verified status continues through all differences.
2. Both startup routes and the CLI reread the journal bytes under the deployment lock. Identical bytes in that command share one parse. The caller receives its own journal value.
3. A new generation may keep an exact current or previous private folder of the same package. Schema 1 folds ASCII case when grouping the expected children of a directory. Every recorded path must also open directly. Two distinct on-disk entries with the same folded name disqualify a folder. The final inventory must be completely readable, including for a directory exclusively created during this update. Failure names the folder and keeps the prior generation selected.
4. A partial update can link the same private relative path from the same package after verifying its size, FILETIME and SHA-256. Prove the volume/file ID and count of names on the open handle. For multiple links, open the journal's eligible names, compare IDs, and count distinct normalized physical names. Account for this transaction's verified intermediate and final names. Unexplained aliases, unavailable identity, a read-only candidate and a changed FILETIME all require independent extraction. A staged link's protection survives replanning. Verify its identity again at placement and pin its final name through commit. Game-root placements use independent files.
5. A source-specific error extracts that file. A link operation reporting an unsupported filesystem capability disables subsequent attempts for the run. An unavailable space query also uses extraction. Separate staging names keep an ambiguous link result out of the extraction destination. After attempting the links, count every outstanding extraction and stock recovery byte in the existing saturated space check, including its 64 MiB reserve. Every extracted stream must satisfy the GMA CRC when present, the declared length and the manifest SHA-256.
6. A read or sharing failure on a game-root destination defers deployment, preserves the selected package and reports the path and retry. A failed update ordinarily leaves the committed generation available for startup. **The revised loader is stricter than 0.16.0 when it has observed private hash damage.** If that generation is still selected, revalidate affected current records, including shared names. An unrepaired or unreadable file vetoes activation for this start and the reason names it. The released loader never made this update-time digest observation. Rollback separately requires every private record to belong to exactly one matching package folder and verifies the target's complete inventory and bytes.
7. Pin the source and destination parents against rename or removal, reject child reparse points and open the mutation source directly. The explicitly selected install can itself be a junction, whose entry and target are pinned. Retire the verified file with handle disposition. Rename the verified file with `SetFileInformationByHandle(FileRenameInfo)`, with replacement clear. Repeated attempts use the same handle. Atomic journal replacement retains its separate replace operation.
8. A sealed extraction retains the original write handle that received the hashed bytes, its final timestamp and its pre-intent flush. That handle excludes writers. Placement reopens the same kernel object with `FILE_FLAG_WRITE_THROUGH` for the rename, without rereading its contents. If the reopen fails, use the retained handle with immediate directory flushes. A filesystem writer unable to transfer its handle requires verification of the reopened file. Backups, rollback copies, staged links and other inputs outside this writer proof are hashed on the mutation handle. Existing payload folders keep their verified reads through publication.
9. Every move is same-volume and no-replace. Both ends of a move of existing material receive explicit directory flushes before it returns. Fresh placements have already flushed their data, their renames request write-through, and every affected directory is flushed before the committing journal can replace intent. Thus the copy-and-delete data flush associated with a cross-volume move never arises. A failed immediate barrier is a completed rename for undo. A failed publication barrier reverses all completed placements. The journal itself retains its flushed temporary and write-through replacement.
10. Choose a free private version directory, adding a numbered suffix when necessary, then claim it exclusively. Before intent, reserve empty directories under staging and flush a receipt of their identities. Each existing `make_dir` intent is implemented as a no-replace rename of its reservation. In-process undo reverses only the completed prefix. Crash recovery checks each reservation and its recorded ID. Two occupied ends, uncertain ownership or a missing receipt leave ambiguous material to the player. Disposable read-only staging links may be unlinked by handle without changing common file attributes. When cleanup still cannot finish, a new run chooses a free staging transaction number and reports it. [On-disk layout](../ON_DISK_LAYOUT.md#statejson-schema-1)
11. The standard gate restores a released writer's two private folders, journal, timestamps and rollback hold from checked-in text. It compares the serialized journal with the frozen input and exercises rollback. Release QA additionally uses the actual released executable in both directions. [CLI fixture](../../loader/cli/tests/shared_payload.py.md)

## Consequences

Whole-folder reuse adds no private copy. A partial runtime update allocates the files that changed and directory entries for verified hard links. Editing a shared file in place affects every generation naming it. A same-size edit with a preserved timestamp can escape an ordinary unchanged start. Updates that carry the file across, verified status, and rollback read its bytes. The released loader can read and write these journals when reinstalled and applies its own original checks. The manifest and journal remain schema 1. [On-disk layout](../ON_DISK_LAYOUT.md#statejson-schema-1)

Recovering a released intent can leave an empty directory in place because 0.16.0 wrote no
directory-ID receipt. An older loader recovering a new intent follows its original recovery
rules. A later installation can choose a fresh private name in either case.

The 16,000-root-file replica has 657 root-content directories, a median of 25 entries, a 99th percentile of 40 and a maximum of 40. Its busiest private directory has 206. These observations set the cache limits above the measured working set. A separate synthetic directory with 32,768 siblings took a median 30.587 ms and about 3.68 MiB of additional private committed memory to list in full. A bounded lookup and a streamed rejection took 9.408 ms and 80 KiB. The inventory rejected its first entry.

Crash tests interrupt first install, linked and fallback updates, whole-folder reuse, rollback and uninstall. They compare the recovered directory tree, link identities, package records, hashes and timestamps with complete generations. The compatibility fixture also runs against a CLI built from the released tag. [Fault tests](../../loader/tests/deploy_faults.py.md) · [Cross-reader test](../../loader/cli/tests/shared_payload.py.md)

Before independent review, on the 16,000-root-file replica, the median unchanged check took 0.267 seconds, a version-only update took 0.802 seconds and replacing a 224 MiB runtime DLL took 2.515 seconds. Three paired runs per case used a machine shared with two other workers' builds. [Released baseline and fixture details](../RESEARCH.md#faster-deployment-checks-and-package-updates-on-a-replica-2026-12-02)

## Measurements after independent review

Three paired trials per case used the same 16,000-root-file, 512 MiB DLL replica on a machine shared with builds from two other workers and synthetic tests. Each first install used a new empty game root. The table gives median process wall time.

| Replica scenario | Released 0.16.0 | Revised |
|---|---:|---:|
| First install | 110.115 s | 194.953 s |
| Unchanged start | 2.173 s | 0.839 s |
| Updated package, identical private payload | 9.299 s | 1.379 s |
| Updated 224 MiB DLL | 11.499 s | 6.517 s |

First installation took 84.838 seconds longer at the median (77.0%). The timings include staging, file and directory flushes, directory reservations and journal publication. The sealed writer test independently verifies the single data pass.

## Alternatives considered

- L1 alone would speed unchanged starts but retain the cost of a second complete runtime. The user approved the recommended payload-only sharing option.
- Restoring the old FILETIME after a matching hash would mutate every existing hard-link name. Extracting leaves the rollback target and any edits in place.
- The prototype could link two names with the same bytes. Requiring the same relative path prevents unrelated private files from becoming aliases. Exact directory checks, direct hashes at promotion and rollback, and rejecting time-only changes account for additional work compared with the prototype.
- A persistent link index or a new journal operation would require downgrade handling. The new directory-ID receipt is disposable and the journal remains readable by 0.16.0. The existing file moves already describe every visible placement. A lookup in the existing map of recorded paths accounts for a move without rescanning every root file for each linked payload file.
- This worker measured synthetic `nlctl apply` replicas. Cold-cache and in-game timings on either startup route remain integration QA under the brief's synthetic-host restriction.
