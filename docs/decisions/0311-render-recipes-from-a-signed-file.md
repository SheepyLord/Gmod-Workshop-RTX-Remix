# 0311: Render recipes from a signed file

- **Status** Accepted 2026-12-02. The user approved the designs with “With Codex, please built all items recorded in the loader-next-designs.md”.
- **Scope** RTX package data, activation, module-load results and client diagnostics. [Signing format and keys](0310-signed-project-files.md)

## Context

The schema-1 manifest allows one set per module. Its four reviewed group digests cover seven rendering fixes for the x86-64 engine. Four variants for the default, prerelease and dev engine already run in the package's engine guard. A signed list lets the project review a game build's new patterns and deliver them through the package. [ADR 0052](0052-scoped-rtx-multiplayer-bootstrap.md) · [ADR 0309](0309-the-packages-native-modules-on-both-engine-lines.md)

## Decision

The combined package lists `native/payload/recipes/render-recipes.json` and its adjacent `.sig` in the manifest's ordinary `files` table. Design 5 proposed a file directly under `native/`. The 0.16.0 parser accepts payload paths and demands coverage by a root declaration only for `native/root/` entries. Its deployer stages and journals every payload member. Activation uses files named by existing features and leaves these two metadata files unused. The manifest remains schema 1. [Package grammar](../PACKAGE_FORMAT.md) · [Manifest reader](../../loader/core/src/manifest.cpp) · [Deployer](../../loader/core/src/deploy.cpp)

The file is strict UTF-8 JSON, at most 256 KiB. Schema 1 contains a positive signed 64-bit `sequence` and up to 64 sets. A set has a lowercase DLL `module`, a printable ASCII `label` of 1-64 characters, `patches`, and optionally `when`. Patch entries use the manifest's bounded byte grammar. Names are unique across the document. At most 1,024 patches are permitted in total, with 32 across all sets naming one module. Each patch gets a preallocated result slot. This per-module ceiling also bounds pre-attach scans. The manifest retains its existing limits.

A set's zero to eight conditions each specify a safe ASCII path below `bin/` and exactly one of `contains` or `lacks`, with 1-64 printable ASCII bytes. Every condition must hold. Unreadable, missing or over-64-MiB input excludes the set, including a negative condition. Startup gathers requests by case-folded filename, reads each file once and releases its bytes before moving to the next. The reports record the first failed condition per excluded set. Files are inspected on disk because the decision must work before engine initialization and the normal starting point has no engine to query. A DLL notification must never call into another game DLL. Each signed patch also requires the exact game-root-relative target `bin/win64/<module>`.

### Engine copies checked for the review

The following are literal byte counts in `bin/win64/vstdlib.dll`. The four recipe target DLLs were also present under `bin/win64` in all four copies. Only file reads were used.

| Copy | Bytes | VEngineCvar004 | VEngineCvar007 | SHA-256 |
| --- | ---: | ---: | ---: | --- |
| x86-64, older copy | 433,488 | 0 | 1 | `2bdec873c93580e47fc2c2377df62073980fbceea04aaf632118086fcb105d7a` |
| x86-64, current copy | 433,488 | 0 | 1 | `858728f130ed73d43a6220549c51678262d8ef689fc5366a12033302adba3ade` |
| public | 344,400 | 1 | 0 | `5072f0613079ea85b189dd4b8518479c10273994061f4e09ab185203ea47efd1` |
| dev | 343,888 | 1 | 0 | `d0fd8b9063bd40415b7e414e3a8168839c1c3607cc75e6d6b673b1a5721776e7` |

Sequence 1 carries seven patches on each line. The x86-64 groups require 007. The default/prerelease/dev groups require 004 and the absence of 007. Three shared recipes appear in both branches with distinct names. Four recipes differ. The 0.16.0 manifest continues to derive its seven from the indexed x86-64 groups and checks their reviewed digest. [Indexed input](../../packages/fixes/recipes/render-recipes.json) ? [Engine guard decision](0309-the-packages-native-modules-on-both-engine-lines.md)

The importer checks the prospective pair, including an indexed counterpart retained during a one-file import. The fixes builder and final combiner validate exact snapshots with the target build's native recipe parser and public-envelope verifier before copying any reserved bytes. They store the verified snapshots. An unsigned document is permitted. A private key, stale signature or unknown signer at the signature name fails the operation. This applies to prebuilt parts and survives the generic combiner's manifest-check opt-out. [Input tooling](../../tools/recipe_inputs.py.md)

Signed authority requires the active, allowlisted distribution owner, one package with that identity, exactly one owned record for its runtime DLL and the player's switch. Both recipe members require unique owned records, size and SHA-256 matches. The reader opens each component relative to the preceding directory handle, refuses reparse points, and pins ordinary directories and the leaf against writes and replacement through the read. Size and data come from the same handle. An unavailable Windows relative-open API costs the signed selection. The captured recipe bytes must still pass purpose-bound signature verification and parsing. [Pinned reader](../../loader/core/src/pinned_file.cpp)

Startup prepares the effective sets, decoded matchers, escaped report data, receipt, notes, conditions and result storage before publishing. Pending mapping events take precedence over the initial query for already-mapped targets. The no-throw activation commit retains the runtime and switches the watcher once. No signed patch can run on an activation that rolls back. A target already mapped at that boundary gets `missed-before-activation`. Its earlier mapping had the manifest policy. It is never patched late. A later genuine remapping gets the new selection. The file format declares no mandatory late fix. The engine guard's separate classic fallback remains available when the player's switch permits it.

The watcher suppresses reviewed owner-manifest duplicates by module, find bytes, offset and replacement against the entire authenticated document, including conditionally excluded rows. Otherwise a rejected engine variant could re-enter through its manifest copy. Other eligible manifest patches follow the original gates. On a missing or invalid pair the manifest selection continues. Sequence and signer are diagnostic. A rollback can select an older signed sequence.

The existing match policy counts across mapped PE sections. A unique match permits a bounded pre-attach write. Signed zero-match results are `absent` and a second match is refused. Each patch checks readable committed pages without touching PAGE_GUARD. Unsupported images or unreadable ranges produce a per-patch refusal and processing continues. A write that crosses differently protected regions is refused. The writer checks copy, cache flush and restoration, and attempts to put the saved bytes and protection back after a failure. Failed flush or protection restoration has a distinct reported result even if repair succeeds.

Notifications use immutable matchers and bounded result slots and signal an event. They neither allocate nor write files. The phase lock coordinates mapping with publication only. A writer outside the loader lock serializes snapshot capture through atomic rename, including across watcher replacement. The manifest's reporting uses this same worker. Each result retains its observation count, latest outcome and an early-mapping flag. File errors reach the loader log once and the next successful snapshot. Delivery after abrupt process termination is best effort. The 0.16.0-era manifest's application policy is preserved. [Module watcher](../../loader/proxy/modules.cpp)

The configuration switch is recorded for every reported start. Each loaded engine guard image reads the matching process's report once at its first open. An explicit false skips all four of its variants, even with `-insecure`. A legacy report without the field and a report permitting recipes retain the guard's own renderer and engine-line checks. The guard recognizes an already-patched unique site as `already` before any thread suspension or write. [Guard implementation](../../engine_guard/render_recipes.cpp)

The client module's authority over Lua still comes from its exact deployed path, enabled config, committed owner and file hashes and the actual in-process runtime. The digest classifier and `render_recipes_refusal` serve the proxy's application, startup and diagnostics, and the CLI preview. The client module needs only an informational answer. Its existing status table exposes `signed_render_recipes` from the loader's completed report for the current process token, active runtime owner, advertised capability and signed receipt. An absent, stale or unreadable report gives false. No client code verifies recipe signatures or grants script or patch authority from this report. [Client catalog](../../loader/client/catalog.cpp)

## Consequences

`status.json` writes a sorted capabilities array at each reported start. A build advertises `signed-render-recipes` when its table trusts at least one key for that purpose. Readers treat a missing array as empty. The shared header also reserves `account-subscriptions`, `self-update`, `accelerator-without-rtx` and `processor-set` for their implementations. Loader 0.16.0 and a new build with no enrolled key can use the same package. [Capability declarations](../../loader/core/include/nl/capabilities.h)

## Alternatives considered

Updating compiled digests for every future engine build would tie a rendering fix to a loader release. Applying all future variants at menu time would require the guard to suspend threads later in startup. A manifest schema change would exclude the released strict reader. The reviewed manifest, signed payload and existing guard each cover their respective loader and engine combinations.
