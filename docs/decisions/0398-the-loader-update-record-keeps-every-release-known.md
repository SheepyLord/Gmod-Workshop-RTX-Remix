# 0398: The loader update record keeps every release known, also when the latest release lists no record

- Status: Accepted 2026-12-13
- Decided by: Claude, preparing the loader 1.1.0 release at the user's request of 2026-12-13 ("Merge all commits and
  publish a workshop update and loader release. Please ensure the changes tested to minimize the possibility of
  problems"), after finding that the release as built would not reach the players it is for. No loader change.
- Builds on: [0317](0317-the-loader-updates-itself.md) (the signed record and the updater),
  [0323](0323-the-loader-update-delivered-with-the-rtx-package.md) (the RTX package delivers the record),
  [0394](0394-loader-updates-install-by-default.md) (updates install by default).

## Context

A loader decides which release it runs before it accepts an update (`installed_version`,
`loader/core/src/loader_update.cpp`): from the install receipt `native-loader/bootstrap-install.json` when there is
one, else by finding its two DLLs' hashes in the record, as the record's own release or among its `known` releases.
The receipt is written by the developer installer and by the updater's own swap; a player who extracted a release's
zip by hand, which is how every 1.0.4 and 1.0.5 was installed, has none. Their loader recognises itself only through
`known`, and answers "The installed DLLs do not match a known loader release" otherwise: no offer, so no automatic
install either (ADR 0394 acts only on an offer the loader made).

`build.yml` makes a release's record from the record published at the latest release, and makes it as the first one
when the latest release lists no record, which drops the history (the known releases and the revoked files). On
2026-12-13 the releases v1.0.4 and v1.0.5 list their zip alone: their other files (symbols, the two DLLs, the record
and its signature) were taken down by hand at some point after 1.0.5's files were imported into the package; nothing
in the repository or the session records says when or why. So:

- 1.0.5's own record was already made as the first one: its `known` is empty, and 1.0.4 is not in it.
- 1.1.0's record would be made as the first one too: an empty `known`, so no hand-installed 1.0.4 or 1.0.5 would be
  offered 1.1.0, and the automatic update of ADR 0394 would reach almost nobody.

## Decision

1. **The signing step continues the record the RTX package delivers** when the latest release lists no record:
   `packages/fixes/loader/loader-update.json` and its `.sig`, which are the latest release's record as
   `tools/loader_update_release.py import` took it from that release (ADR 0323). It is stored as plain bytes (no Git
   LFS, no line-ending conversion), so a checkout without Git LFS content has it. `make` believes it only once the
   release build's `nlctl` verifies its signature for `loader-update`, as it does a downloaded record. A record the
   latest release does list is still downloaded and comes first; without either, the record is the first one, as
   before.
2. **Older releases stay known.** `loader_update_release.py make --known <folder>` (repeatable) takes an older release's
   own published record and signature, verified the same way, and adds that release's DLL pair to `known` when the
   history lacks it; a release not older than the new one, or a record that does not verify, stops the signing. Its
   revoked files stay revoked. `known` is kept oldest first. The signing step passes every folder under
   `tools/ci/loader-releases/`, which holds 1.0.4's record and signature exactly as released (from the package's
   commit `4b480bf5`, kept byte for byte by `.gitattributes`). 1.1.0's record therefore knows 1.0.4 and 1.0.5.
3. The old releases' pages are not changed: the files taken down stay down.

## Consequences

- A hand-installed 1.0.4 or 1.0.5 is offered 1.1.0 by the record the package delivers, so ADR 0394's automatic install
  reaches it (a 1.0.4 whose `wsock32.dll` Windows Defender removed still cannot update itself: the updater needs both
  DLLs).
- Should the latest release's record be taken down again, the next release continues from the package's copy; the
  package's copy names the release the package delivers, which is the latest one once the usual import has run.
- Measured with the real records (a dry run of `make`, nothing signed): sequence 1797212190 against 1.0.5's
  1796305141; `known` = 1.0.4 (`ce1d2a1f...`, `50540514...`) and 1.0.5 (`34a74cf3...`, `fb5a547e...`).
- Tests: `test_loader_update_release.py` (a chain broken by a first record, repaired with `--known`; a duplicate, a
  newer release, a changed record and `--known` outside make refused), `test_build_workflow.py` (the signing step run
  as written with stand-ins: the delivered record copied and continued, a published record still first, a delivered
  record without its signature not used, the older releases' folders passed on).
