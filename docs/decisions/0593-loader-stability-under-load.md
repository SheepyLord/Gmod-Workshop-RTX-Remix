# 0593. Allow concurrent readers and keep startup and exit work at normal priority

Accepted for loader 1.1.1 on 25 December 2026. The player approved all five changes from
`loader-steady-start` subject to review and testing. The integration takes the five changes
from `c14099aac` through `73ae0fde0`, preserving newer test and package work on the main line.

## Files in use

1. In the deployer's existing verified-file deletion path, request POSIX unlink semantics with
   the image section check. On a supporting file system a scanner holding a share-delete handle
   can finish its read while the name disappears. Keep the classic disposition fallback.
   File identity, parent checks, protected images and immutable game files retain their safeguards.
2. When locking the deployment, request read and write access and share only reading.
   Readers that permit a writer can coexist. Another deployer still requests write access and
   cannot acquire the same lock. An older loader's exclusive lock remains incompatible.

## Updating

3. Keep the check for released bootstrap files inside the update helper's existing retry loop.
   A temporary file-system exception during that check is retried after half a second. Log a
   recurring identical failure once. Keep the existing deadline and all verification steps.
4. Use the extended path to inspect the version of each staged image and include the Windows
   error on failure. Omit the linker's unused DLL manifest from the bootstrap pair to avoid
   the Windows sidecar lookup exhausting the remaining path length when loading a saved helper.
   This covers the tested long updater paths. It does not remove other engine or runtime path
   limits. An older installed helper may need one manual upgrade.

The client still records the same approval. The running-loader list also recognizes 1.1.1,
with an updated test digest for the reviewed code. The journal, signature, approved keys and
consent formats stay unchanged. An offer for the new release requires a separate signed record.

## CPU load

5. The evidence worker and the external observer run at normal priority because startup,
   shutdown or an update may wait on them. The memory worker waits and takes its first sample
   at normal priority. Only later samples enter background mode, scoped to the sample and restored
   even after an exception. The busy-machine tests no longer mask the loader's thread priorities.

The coverage includes scanner-held files, old and new competing locks, recovery at interrupted
operations, both update routes, long paths, an access failure during the helper's check and
live observer priorities. See [the release report](../handover/loader-111-report.md).
