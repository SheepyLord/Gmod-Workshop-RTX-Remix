# 0315. A running game that is known does not block deployment in another install

- **Status** Accepted 2026-12-02. The user approved the design with “With Codex, please built all items recorded in the loader-next-designs.md”.
- **Scope** Deployment commands and both loader startup routes.

## Context

In R27 a game in one install kept another install from deploying. Windows listed the executable but denied the loader a handle to read its image path. A deployed file may still be in use when its game cannot be opened. [R27 report](../handover/R27-report.md)

## Decision

Both routes publish a claim on the game’s startup thread before deployment. Two non-inheritable kernel handles live until process exit. A session-local page-file mapping named for the PID and process creation FILETIME contains the absolute normalized game root in UTF-16. A mutex name contains that identity and the SHA-256 of the exact root bytes. The startup thread creates the mutex with initial ownership. Publication refuses a pre-existing object of either name.

A reader copies the bounded mapping, derives the mutex name and asks Windows for its owning process and thread with the runtime-bound `NtQueryMutant`. Only the candidate PID with a current owning thread authenticates those root bytes. Another user who predicts the names or supplies a mapping and a mutex of their own can prevent publication, but Windows identifies that mutex’s actual owner. The normal kernel DACL bounds access. An inaccessible claim, including one in another logon session, supplies no evidence.

Toolhelp supplies names and parents. The runtime-bound system process list supplies birth times even when opening a process is denied. Its x64 record bounds and offsets are checked, including a cross-check of the running loader’s own birth time against `GetProcessTimes`. The additional mapping and ownership APIs are bound at runtime. With an open handle the documented process time and image queries are also available. A new PID incarnation cannot inherit its predecessor’s claim. An exited thread loses mutex ownership even if a reader briefly keeps a kernel handle. An unfamiliar Windows layout withholds the corresponding evidence.

The deployer compares normalized roots by case-insensitive Windows ordinal comparison. A matching claim or matching image defers writes. A verified foreign claim, a readable foreign image or a confirmed exit clears that candidate. A possible game with neither form of identification defers writes and its report gives the PID and reason. A partial enumeration also defers. The excluded game’s earlier, positively identified root launcher remains part of its own start. Participating processes can also be identified by claim when a game update renames the executable. [Implementation](../../loader/core/src/game_claim.cpp)

## Consequences

Two installations can deploy independently while a second start in one installation still observes its live game. The released 0.16.0 and vanilla games continue through the image-path check. There is no disk file to clean after an ordinary exit, crash or forced termination. A copied or stale claim cannot serve as proof. The synthetic test makes a child deny new process opens, tries both roots, terminates the child and tries a forged claim for a second child. [Synthetic host test](../../loader/proxy/tests/running_game_claims.py.md)

## Alternatives considered

A delete-on-close file under one installation would need a second locator to discover an unknown foreign root and a way to authenticate the holding process. A PID-named mapping alone would let a different process publish a foreign-root answer. A timeout would guess whether writes were safe.
