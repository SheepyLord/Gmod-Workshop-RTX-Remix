# 0317. The loader updates itself

**Status** Accepted. On 2026-12-02 the user approved “With Codex, please built all items recorded in the loader-next-designs.md”.

## Context

Replacing either bootstrap changes the native code that runs before the engine. A Workshop update can tell the player a release exists. Authority to replace the bootstrap comes from the project's release signer and a separate decision by the player. The signed-file format and key enrollment are shared with render recipes. [Design 1](../handover/loader-next-designs.md) · [ADR 0310](0310-signed-project-files.md)

## Decision

The existing reminder gains **Review update**. The diagnostics panel also offers **Check for a loader update** when the verified menu module provides the request. Both call the same zero-argument function in the engine's actual menu realm. The module checks the current process token, active RTX status and `self-update` capability and resolves one export of the participating, already loaded bootstrap. The capability requires a compiled key for `loader-update` and a complete System32 WinHTTP binding. A second click while a window is open is ignored. Requests are at least 30 seconds apart. A package without that verified menu bridge continues to offer manual installation.

The native dialog runs on its own thread, uses Windows font-relative sizing, and offers **Install on restart**, **Open the release page** and **Not now**. The dialog does network work on a separate thread. It shows the installed and offered versions, file names, sizes, verified key and the consequences of consent. Seven catalogs supply the interface. A failed check has a visible explanation and a local log entry. A helper result can be read at the next review.

A review fetches `loader-update.json` and its detached `.sig` at the project's fixed GitHub `releases/latest/download/` endpoint. A missing record is an ordinary “no update information yet” result. The client bounds both bodies before using ADR 0310's verifier on the exact bytes. Schema 1 requires the following fields. Duplicate and unfamiliar keys are refused at every level.

| Field | Accepted value |
| --- | --- |
| `sequence`, `issued`, `expires`, `disabled` | Positive signed 64-bit sequence, two UTC calendar timestamps in `YYYY-MM-DDTHH:MM:SSZ` form and a boolean. Validity includes the issue time and ends at expiry. |
| `release.version`, `release.url` | SemVer with no build metadata, at most 128 bytes, and exactly the project's `releases/tag/v<version>` URL. |
| `release.zip` | `asset`, `size`, `sha256` for the manual bundle `gmod-native-loader-<version>+<revision>.zip`. The revision has 7–40 lowercase hex digits. Its size is positive and at most 256 MiB. |
| `release.files` | Exactly `bin/win64/winmm.dll` and `bin/win64/wsock32.dll`, each with `asset`, `size`, `sha256`. Asset names are `gmod-native-loader-<version>-<dll name>`. Each size is positive and at most 16 MiB. |
| `revoked`, `known` | Unique lowercase SHA-256 strings, and earlier versions with the `winmm` and `wsock32` digests of each pair. Only the released 0.16.0 single-file form may omit `wsock32`. Versions and pairs must be unambiguous. |

The WinHTTP session uses direct HTTPS with bounded waits, no cookies or automatic authentication, a product/version user agent and application-checked redirects. The initial DLL requests use the project's exact `releases/download/v<version>/<asset>` shape. Redirects can stay on `github.com` or reach the two named release asset hosts. Metadata is limited to 64 KiB, its signature to 8 KiB. DLLs are checked against their signed size and hash before the loader examines any PE or resource bytes. A resource-only mapping checks the AMD64 DLL header and the project's original filename, internal name, product name and version. The offered version must be newer. Accepted sequences, their exact record digest, cumulative revocations and failed trials survive restarts.

Installation stages the verified files, record and signature on the game volume. It copies the running proxy into `updates/helper-<sha256>.dll`, verifies the copy, and durably records consent for this version, sequence, timestamp and pair. The only executable used to host the copy is System32's `rundll32.exe`. A restricted inherited handle protects the copy while the child loads. After waiting up to twelve hours for games, observers and deployment locks, the helper authenticates the local record again and checks consent, time, sequence, revocation, PE identity and the installed files. The installer receipt takes precedence. When it is absent the pair must occur in the signed release history. The helper checks Steam's current app 4000 install and cached depot identities and refuses an owned DLL or symbols path, unknown inventory, a link, an edited file or an active off switch.

Immediately before replacement the helper fetches the policy again. A signed withdrawal, revoked digest or changed release cancels consent. A missing record, unavailable connection or unverifiable online result defers installation. A newer live record may authorize the same two digests. The original consent record must still be valid. A later accepted policy is retained with its signature so a restart cannot forget a withdrawal. No game startup initiates a network request.

| Durable state | Entry and exit |
| --- | --- |
| No journal | Ordinary start. Successfully verified staging and the native Install action create `pending`. |
| `pending` | Original pair stays usable. With all files backed up and checks satisfied, write `swapping`. Withdrawal or invalid consent gives `cancelled`. An offline exit leaves `pending`. |
| `swapping` | A game start only forwards. Replace each checked DLL with a write-through rename, retire backed-up symbols, then publish the refreshed installer receipt. Success gives `trial`. Interrupted work is undone through `restoring`. |
| `trial` | A matching new loader counts its startup before ordinary work. An exception leaves the count in place. Normal handoff writes `committed`. An enabled start that finds two unacknowledged attempts, or a mismatch, stays vanilla and arranges recovery after exit. Disabled starts spend no attempt. |
| `restoring` | Validate all backups and destinations before replay. Restore receipt and symbols, then the DLLs in reverse order. Recovery resumes after an interruption. Completion gives `rolled_back`. |
| `committed` | Matching pair starts normally. Backups remain available for repair. A new consent can begin the next update. |
| `rolled_back`, `cancelled` | Matching original pair starts normally. Failed trial versions are remembered. A later eligible release needs new consent. |

The three process off switches precede a trial. The helper also honors a disabled loader config. A game cannot run loader work from a partial swap. Simultaneous helpers serialize on one install, and a trial attempt has one judge. Restoring checks that each destination still contains one of the two recorded states. A conflicting edit requires manual inspection. The installer’s schema-1 receipt is refreshed with uppercase hashes, absent new symbols and its original-file records. Recovery restores the old receipt byte-for-byte, including its previous absence.

## Consequences

A working loader with this feature and a compatible menu module can update the next release. Moving from the public 0.16.0 still needs one manual installation. The release workflow needs a release-trust public key, the corresponding signing secret and verified release history. The repository identifies the published single-DLL bundle but does not record that DLL's SHA-256. The history placeholder blocks signing until the release custodian fills it. The player’s repair command uses the saved helper from the running version that accepted consent. It also works when neither updated DLL starts. The player guide includes manual restoration. [Player guide](../../dist/README-native-loader.txt) · [On-disk layout](../ON_DISK_LAYOUT.md)

## Alternatives considered

Design 1 proposed a signed zip. The record still identifies that zip for manual installs. The updater downloads two individual, digest-bound assets so no archive extraction runs on network input. The design also considered keeping a watcher alive until the next game startup. The new loader judges its own handoff, allowing two attempts and releasing the helper after installation even when the next game is days away. An interrupted swap recovers the old pair from durable backups. A broad Lua file-writing, downloading or shell API would expand package authority. The verified menu module instead sends one data-free request. Local test sources and fixture keys exist only in test proxies. Manual installation remains available where the verified bridge or Steam inventory cannot establish authority.
