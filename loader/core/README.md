# loader/core/ (`nl_core`)

Static library holding the loader logic that can run outside the game. Both bootstrap DLLs, the
`nlctl` CLI and the unit tests share it. M2 built archives, manifests, discovery and planning;
M3 added deployment; M4 added activation. Loader 0.16.0 (R22):
`deploy::Options::progress` receives the run's phase and the bytes it unpacks, for the bootstrap's
loading window ([ADR 0128](../../docs/decisions/0128-a-loading-window-while-start-up-unpacks.md)).

R7-B replaces the memory percentage warning with strict 18 GiB free-commit / 24 GiB total
thresholds derived from saved R6 sessions; see [the measurements](../../docs/RESEARCH.md#r7-b-commit-headroom-from-the-saved-r6-runs-2026-11-01).

R7-B also extends `include/nl/evidence.h` / `src/evidence.cpp` with exit-code classification,
fresh same-session commit inference, an external-observer `finish`, receipted exit-report JSON
and a clean/abnormal end marker reused at the next start. A per-root mutex serializes collectors;
exact start-marker bytes reject changed or different sessions. This code has no Windows UI.

| File | Purpose |
|---|---|
| `include/nl/performance.h`, `src/performance.cpp` | Pure R6 adapter/class/VRAM tier classification and interface I2 serialization (ADR 0062) |
| `include/nl/gpu_diagnostics.h`, `src/gpu_diagnostics.cpp` | Read-only one-start marker probe, local diagnostics-layer/dump-folder preparation and atomic next_start consumption (ADR 0062) |

| `include/nl/memory.h`, `src/memory.cpp` | R6 local memory samples through runtime-loaded DXGI and kernel counters; UTC/byte CSV, bounded rotation with ownership receipts, strict system-commit warning thresholds and a latest-only menu snapshot |
| `include/nl/memory_profile.h`, `src/memory_profile.cpp` | Pure R13 memory profiles (ADR 0101): below minimum, minimum, recommended or high from the largest adapter's VRAM and the total RAM, the `remix.memory_profile` override, the per-profile budgets (characters kept ready, game-texture GPU budget, CPU copies), `activation.memory` JSON and the runtime's D3D9 layer text |
| `include/nl/evidence.h`, `src/evidence.cpp` | R6: classify the previous session, archive local logs/dumps with full source sharing before runtime log truncation, and retain five intact archives within 200 MiB; never modify original evidence or prune user-edited copies ([ADR 0063](../../docs/decisions/0063-local-session-evidence-and-memory-telemetry.md)) |
| `CMakeLists.txt` | Defines `nl_core` (links the LZMA SDK decoder `nl_lzma` privately); generates `nl/version.h` |
| `include/nl/core.h` | `nl::version()` |
| `include/nl/game.h`, `src/game.cpp` | `nl::game` names the two 64-bit layouts (`bin/win64/gmod.exe` and the root's `gmod_win64.exe`) and the bootstrap paths (`bin/win64/winmm.dll` and `bin/win64/wsock32.dll`). It checks game process names, matches a full executable path to a root, and detects the installed layout, checking `bin/win64/gmod.exe` first. [ADR 0308](../../docs/decisions/0308-the-loader-on-the-main-branches.md) |
| `include/nl/version.h.in` | Template for the generated `nl/version.h` (`NL_VERSION_*` macros from the CMake project version) |
| `include/nl/crc32.h`, `src/crc32.cpp` | CRC-32 (zlib / PKZIP / GMA polynomial), one-shot and incremental. Eight-byte table updates, bytewise tails and a reference test preserve the GMA checksums |
| `include/nl/enhancements.h`, `src/enhancements.cpp` | Selects raw subscribed Workshop members, verifies the archive and retains the open handle. Exposes checked texture ranges and content-addressed packets for the session. [ADR 0595](../../docs/decisions/0595-read-workshop-enhancements-in-place.md) |
| `include/nl/gma.h`, `src/gma.cpp` | GMA reader: `Source` streams (`MemorySource`, `FileSource` shares reads and rename/delete with Steam and denies in-place writes, `skip` seeks), `detect_container`, `read_index`, `verify` (one pass over all contents: file CRCs, optional archive CRC, trailing data), `open_archive` (plain or LZMA-wrapped), `read_entry` (one file, CRC-checked), `extract` (the wanted files of an archive in one pass to an `EntrySink`, CRC-checked, skipping the rest), `path_key` |
| `include/nl/lzma.h`, `src/lzma.cpp` | `lzma::Source`: streaming LZMA-alone decoder over the LZMA SDK, with GMod's optional 8-byte footer |
| `include/nl/json.h`, `src/json.cpp` | Strict JSON parser (`json::parse`, `json::Value`) and `json::quote` |
| `include/nl/legacy_detect.h`, `src/legacy_detect.cpp` | Bounded sparse PE export detection of an independently installed Remix runtime, without loading it; for a file below a game root, links are refused below the root only |
| `include/nl/legacy_migrate.h`, `src/legacy_migrate.cpp`, `src/legacy_stock_data.h` | Read-only legacy archive/recovery planning and hash-only upstream/Steam catalogs (the built-in one, or a synthetic one for tests); links stay in place, Steam's files are restored all or none; deploy executes it in the normal transaction and deploys without it when it cannot be planned ([ADR 0042](../../docs/decisions/0042-legacy-remix-migration.md)) |
| `include/nl/utf8.h`, `src/utf8.cpp` | UTF-8 validation shared by the JSON parser and the path rules |
| `include/nl/paths.h`, `src/paths.cpp` | Path rules for anything a package names, and the game-root areas packages may write to |
| `include/nl/manifest.h`, `src/manifest.cpp` | Manifest schema 1: strict `parse` (paths the loader deploys must also be ASCII), `check_contents`, SemVer `parse_version` / `compare` ([docs/PACKAGE_FORMAT.md](../../docs/PACKAGE_FORMAT.md)); layout 2's prefix and suffix (`kDataStaticPrefix`, `kDataStaticManifest`, `kDataStaticSuffix`) and `manifest_name`, a manifest's name in either layout (ADR 0391) |
| `include/nl/package.h`, `src/package.cpp` | Package contents from a `.gma` or a development folder (links and reparse points refused), `Contents::extract` (wanted files streamed to a `Sink` with bounded memory), and `load` (manifest read, parsed and checked; `manifest_sha256` of its bytes). Two layouts ([ADR 0391](../../docs/decisions/0391-two-package-layouts.md)): a container decides its `Layout` once from its stored names (`layout()`); layout 2 (`data_static/native-loader-package/<id>/`) is presented under layout 1's names (`native/manifest.json`, `native/<x>` for `<x>.dat`) to `entries`, `read` and `extract`, its other files not at all; both layouts, two manifests or a file under the prefix outside its rules is a `LayoutInfo::problem` that `load` throws, as it throws a folder that is not the manifest's id |
| `include/nl/vdf.h`, `src/vdf.cpp` | Valve KeyValues reader (Steam `.vdf`/`.acf`, GMod's `addonnomount.txt`) |
| `include/nl/config.h`, `src/config.cpp` | `native-loader\config.json` schema 1: the allowlist and switches; strict, unknown keys rejected |
| `include/nl/discovery.h`, `src/discovery.cpp` | Finds allowlisted sources without the Steam API: the game's library (or `libraryfolders.vdf`), item archives, `appworkshop_4000.acf`, `addonnomount.txt`; then the subscribed items whose `.gma` lists a package manifest in either layout (`lists_native_manifest`, `manifest::manifest_name`; [ADR 0391](../../docs/decisions/0391-two-package-layouts.md)), as content-only candidates ([ADR 0027](../../docs/decisions/0027-content-packages-from-any-subscription.md)). Subscribed means Steam's `WorkshopItemDetails` names an account of this computer in `subscribedby` (`subscribed_by_an_account`), not merely installed: an item a server had the game download is no candidate, a deployed one without a subscription is removed like an unsubscribe, and without a readable record nothing is new and the deployed ones stay ([ADR 0111](../../docs/decisions/0111-content-packages-only-from-subscribed-items.md)) |
| `include/nl/content.h`, `src/content.cpp` | What a content-only package may hold: GMod's Workshop whitelist (`workshop_whitelisted`, gmad's table), Remix mod data (`remix_mod_file`), and `problem` (any native code, or a file outside those, ADR 0027) |
| `include/nl/reshade.h`, `src/reshade.cpp` | ReShade in RTX sessions ([ADR 0028](../../docs/decisions/0028-reshade-in-rtx-sessions.md)): `probe` (the bin folder and applicable executable-side `ReShade.ini`, safe detection of `[INSTALL] BasePath`, the RTX sessions' own `native-loader/reshade/ReShade.ini`, the package's layer manifest), `parse_layer`, `plan` (`remix.reshade` auto/on/off), `migrate` (the game's settings with every path made absolute and the presets pointed to copies), `fresh`, `is_preset` and `prepare`, which makes the folder and its settings once and never writes the game's ReShade |
| `include/nl/planner.h`, `src/planner.cpp` | `consider` (load each candidate's package) and `make_plan` (precedence, one runtime, root overlaps; [ADR 0006](../../docs/decisions/0006-package-precedence-and-planning.md)) |
| `include/nl/sha256.h`, `src/sha256.cpp` | SHA-256 from Windows CNG; `bcrypt.dll` is loaded from System32 by full path on first use, so the bootstrap's import table stays KERNEL32-only |
| `include/nl/fs.h`, `src/fs.cpp` | The deployer's file-system layer: `FileSystem` (every change; `win32()` with flushed files, handle-bound renames whose durability `Parents` sets (each rename's two folders flushed before it returns, or within a transaction at its barriers, write-through as well on volumes without NTFS's metadata log; ADR 0312) and retries while a scanner has a file open; `Counting` for fault injection), `write_atomic`, `remove_tree`, and reads that never follow links (`stat`, `hash_file`, `list`, `read_file`, `refuse_links`); extended-length paths throughout. Under Wine only, a folder `FindFirstFileW` cannot list for a sharing violation is read through a handle of its own (`visit_by_handle`, GitHub issue 33, [ADR 0379](../../docs/decisions/0379-garrys-mod-under-proton.md)) |
| `include/nl/journal.h`, `src/journal.cpp` | `native-loader\state.json` schema 1: `parse` (strict; paths checked against the folders the loader manages), `serialize`, `load`, atomic `save` ([docs/ON_DISK_LAYOUT.md](../../docs/ON_DISK_LAYOUT.md)) |
| `include/nl/deploy.h`, `src/deploy.cpp` | The deployer: `apply`, `rollback`, `uninstall`, `recover` (each one transaction, with lock, recovery and clean-up) and read-only `status`. `game_running` checks `bin/win64/gmod.exe` and the root's `gmod.exe` and `gmod_win64.exe`. From inside the game it also checks for other processes of the same executable, including after a rename. [ADR 0007](../../docs/decisions/0007-transactional-deployment.md) |
| `include/nl/activate.h`, `src/activate.cpp` | `activate::plan`: a pure function turning the deployed generation + config + environment + command line into what start-up loads (d3d9.dll, DLL-search folder, vulkan preload), sets (config-file layer lists, naming short copies of the package's layers in `native-loader/remix` ([ADR 0036](../../docs/decisions/0036-remix-layers-as-short-copies.md)), and package env, the user winning) and adds (launch arguments the user did not pass); `activate::use_sources` for copies the bootstrap could not write; [ADR 0008](../../docs/decisions/0008-activation-at-startup.md) |
| `include/nl/patch.h`, `src/patch.cpp` | M5 patch sets: wildcard pattern search (`find`), the sections of a mapped PE32+ module, and `apply`, which writes a patch only where its pattern occurs exactly once across the module ([ADR 0010](../../docs/decisions/0010-rtx-session-extras.md)) |
| `include/nl/session.h`, `src/session.cpp` | M5 session console variables: `config.cfg` values, the restore record (`native-loader/session_cvars.json`), the generated cfg text, and `plan`, which decides per start what to record, run (`+exec`) and restore; `hidden_addons`, the add-on folders of `requires_remix` packages that a start without a runtime hides ([ADR 0013](../../docs/decisions/0013-rtx-only-addons-hidden-without-rtx.md)) |
| `include/nl/cmdline.h`, `src/cmdline.cpp` | Command line: `tokenize` / raw `argument_spans` / `has_arg`, validated transactional `swap_records` (Buffer/Length/MaximumLength and USHORT limits), `append_arguments` and guarded `rewrite_arguments` for kernelbase W/A plus the PEB. Rewrites verify the expected wide line and original ANSI ACP conversion first. A move-only `SwapResult` supports explicit/automatic exact-descriptor restore or committing buffers for process lifetime; write failure restores every attempted slot. |
| `src/version.cpp` | `nl::version()` |
| `include/nl/wine.h`, `src/wine.cpp` | `nl::wine`: the Wine version and build string from ntdll's `wine_get_version` and `wine_get_build_id`, empty on Windows, whose ntdll has neither. Every Wine-only branch of the loader asks `wine::active()`, so Windows never takes one ([ADR 0379](../../docs/decisions/0379-garrys-mod-under-proton.md)) |
| `include/nl/startup.h`, `src/startup.cpp` | Startup preparation and pure keep-last-good policy: config/journal preflight, current-PID-only exclusion, explicit disabled sources versus unavailable ones, safe contention/pending decisions ([ADR 0009](../../docs/decisions/0009-startup-deployment-last-good.md)); the user's withdrawals that do not wait (`withdrawn_packages`, `carried_forward`, `unsubscribed_previous`, [ADR 0313](../../docs/decisions/0313-workshop-packages-follow-the-signed-in-account.md)) |
| `include/nl/status.h`, `src/status.cpp` | Startup status schema 1 and matching log fields; atomic per-PID temporary-file replacement; uninstall removes generated status and the empty data folder, preserving unrelated files. R19 (proxy F-02): the RTX session marker `garrysmod/data/native-loader/rtx-session.txt` (`hold_session_marker`: delete-on-close, read sharing only, so it exists exactly while the game that holds it runs; `clear_session_marker` removes one a power loss left), which the companion's render guard requires next to an "active" report |

## GMA reader rules

Archive bytes are untrusted. The reader follows `tools/gmapack/gmapack.py` where real archives
agree with it, and real archives where they do not:

- `GMAD` versions 1-3; strings at most 16 MiB; at most 1,048,576 entries (`gma::Limits`).
- Empty paths, duplicate paths (ASCII case and `\` vs `/` folded) and negative sizes are rejected;
  size sums that would overflow are rejected.
- An entry CRC or archive CRC of 0 means "written without a CRC" and is not checked.
- The 4-byte archive CRC trailer is **optional**: 19 legacy Workshop items end right after their
  last file. A stream that ends inside the contents or 1-3 bytes into the trailer is truncated.
- Every failure is a `gma::FormatError` naming the field being read.

## LZMA rules (`*_legacy.bin`)

- LZMA-alone header: properties byte below 225, dictionary at most 256 MiB, size known or not.
- Decoding streams into the caller's buffer with memory bounded by the dictionary; reads return what
  is decoded so far, so damage past the bytes a caller needs (an index) does not fail it.
- After the declared size: an optional end marker, then nothing, or exactly GMod's 8-byte footer
  (32-bit size that must match, then `0xBEEFCACE`). Any other trailing byte, an early end, an overrun
  or corrupt data is a `FormatError`.

## JSON rules

Strict RFC 8259: UTF-8 (no byte-order mark), no comments, trailing commas, NaN or Infinity,
duplicate keys or NUL characters; nothing after the value. Limits: 1 MiB per document, depth 32,
64 KiB per string, 100,000 values (`json::ParseLimits`). Errors give the byte offset.

## Path rules

`paths::problem` refuses: empty or over 1,024 bytes; invalid UTF-8; control characters; `\`; `:`
(drive letters and alternate data streams) and `< > " | ? *`; absolute paths; empty, `.` or `..`
components; components over 255 bytes, starting with a space or ending with `.` or a space; Windows
device names with any extension (`con`, `nul.txt`, `com0`-`com9`, `lpt0`-`lpt9`, superscript ports,
`conin$`, `conout$`); `~` followed by a digit (8.3 short names).

Package root files may only target these areas (`paths::root_area`):

- `rtx-remix/mods/<mod>/...`;
- `garrysmod/lua/bin/...`;
- `garrysmod/addons/<addon>/...` (M5);
- `garrysmod/data/<folder>/...` (M5; not `native-loader`).

In the three folder areas a file must be inside a named folder (`paths::file_depth_ok`).
`garrysmod/cfg` is not an area: it holds Steam depot files
([ADR 0014](../../docs/decisions/0014-r1-hardening.md)).

## Deployment rules

The full design is [ADR 0007](../../docs/decisions/0007-transactional-deployment.md); in short:

- Every change to the disk goes through an `fs::FileSystem`, so tests can interrupt any one of them.
  Reads use the free functions in `nl/fs.h`.
- A run stages and checks everything (size, CRC-32, SHA-256) before anything in place changes. It
  records the steps in the journal (`pending`), renames within one volume, then commits. An
  unfinished transaction is undone by the next run, step by step, each step only if it happened.
- Only files the journal records are deleted, and only after a full SHA-256 shows they are
  unchanged. A changed `replace-owned` file is moved to `backup/edits` and the package's copy put
  back; someone else's file in a package's way is moved to `backup/originals` and put back once no
  generation names its path; an identical one is adopted (ADR 0035). The loader never deletes either
  folder's files. Folders go only when empty.
- R19: a displaced file never lands on a place that is taken. When `backup/originals/<path>` already
  holds a file the journal does not list (an uninstall left it there, "put it back by hand"), the file
  found now is kept as a changed copy instead, with a note (M5); a taken `backup/edits/<tx>/<path>`
  (copies from before an uninstall reset the transaction numbers) becomes `backup/edits/<tx>-<n>/<path>`.
  Files moved into either folder are hashed just before their move: one that changed since the run
  planned fails the run, which undoes itself, and the next run plans with it as it is (NLCORE-03).
- Nothing is placed, moved or deleted through a link anywhere below the game folder.
- Clean-up never stops a command: what it cannot delete now stays listed, with a note, for the next
  run; uninstall keeps the journal until everything is gone, the files earlier runs could not delete
  included (NLCORE-01).
- A run with nothing to do makes no change at all, except removing what an earlier pass of the same run
  staged for a package that then failed its checks (NLCORE-02).
- Declared sizes are untrusted: the free-space sums saturate instead of wrapping, and a package that
  declares more than the whole volume holds is skipped as broken (NLCORE-05). One that only needs more
  free space than there is stops the run, as before.
- A rollback refuses while a root file both generations share is missing or changed, since no copy of
  it is kept anywhere; `apply` puts it back first (NLCORE-04).

## Rules for code here

Windows CNG providers are bound lazily. Hashing, signing, verification, key management and recipe or condition reads
require an ordinary thread outside the loader lock. Startup preparation, RuntimeActivation::apply and nlctl are safe
entry points. A DLL notification may use only the precompiled, allocation-free pre-attach patch operation.
Core has no Windows UI. Fault injection exceptions must reach the deployer tests. Every public function is covered in [`../tests`](../tests/README.md).

`fs::Parents` pins mutation parents, and `FileSystem::rename` and `erase` act on open file handles.
A sealed writer transfers the original extraction handle. The deployer hashes other sources through
their mutation handles, verifies private link ownership and completes directory flushes before journal
publication. The directory reservations and their interruption receipts live in staging.
[ADR 0312](../../docs/decisions/0312-faster-unchanged-starts-and-package-updates.md)

The CNG provider handle lives for the process. A thread-local pointer refers to the journal parse
owned by the current startup scope. Other state belongs to the caller. Keep Windows UI out of the
core and keep the bootstrap's loader-lock restrictions. The fault tests simulate a crash with an
exception that must propagate, so avoid `catch (...)`. Every public function is covered in
[`../tests`](../tests/README.md).

## Project signing and render recipes

| Files | Responsibility |
| --- | --- |
| `include/nl/signatures.h`, `src/signatures.cpp`, `src/signature_cng.h`, `src/system_crypto.h` | Purpose-bound file digest, strict detached signature format, base64 and System32 CNG verification. |
| `src/project_json.h` | Required and allowed JSON fields in the project-file formats. |
| `src/signing.cpp` | CLI-only P-256 generation, signing, and current-user DPAPI private-key protection. |
| `src/trusted_keys.cpp`, `src/project_keys.inc` | Compiled public table, release filter and empty-release build check. Test binaries substitute their own table. |
| `include/nl/render_recipes.h`, `src/render_recipes.cpp` | Journal-bound recipe files, shared manifest patch grammar, duplicate matching and session receipts. |
| `include/nl/capabilities.h`, `src/capabilities.cpp` | Capability names and those this build can authorize (`signed-render-recipes` with a key trusted for recipes, `accelerator-without-rtx`, `processor-set`, `self-update` with a key trusted for loader updates and System32's `winhttp.dll`); `status::serialize` adds `account-subscriptions` for a start that used the account's list and sorts the array (ADR 0311, ADR 0313, ADR 0317). |
| `include/nl/game_claim.h`, `src/game_claim.cpp` | Publish and authenticate a live install claim and identify which running games defer deployment. |
| `include/nl/processor_set.h`, `src/processor_set.cpp` | Read Windows cache and CPU-set records, rank the last-level caches and optionally set process-default CPU sets. |

Signing and recipe authentication run in ordinary startup or CLI code. The module watcher consumes an immutable verified selection. [ADR 0320](../../docs/decisions/0320-signed-project-files.md) · [ADR 0311](../../docs/decisions/0311-render-recipes-from-a-signed-file.md)

`include/nl/secret.h` owns wiping storage for narrow and wide key material. `src/base64.h` uses the same codec with public or wiping output storage. `src/fixture_points.inc` supplies the compile-time production exclusion check and the test-only public rows. `include/nl/pinned_file.h` and `src/pinned_file.cpp` open the game root following a junction at or above it, then each component below it relative to the handle of the one before, refusing a link there; every handle shares read, write and delete as an ordinary reader does, and the leaf's size and bytes come through one handle (ADR 0311). `src/patch.cpp` compiles patterns before notification and checks mapped pages, protection restoration and instruction cache flushing.

`src/performance.cpp` classifies the adapter and formats its final effective low-memory choice. `src/startup.cpp` runs the proxy's enabled callback after validating the
configuration and before discovery. Deployment space failures carry exact byte figures
for the native first-install notice. [ADR 0314](../../docs/decisions/0314-small-fixes-of-the-next-loader.md)

ADR 0313 adds `include/nl/account_subscriptions.h` and `src/account_subscriptions.cpp`. The reader validates the signed-in account's list for app 4000, ignores values it does not need, makes only an unclear item unknown, and reads a list that changed while it was read again within 140 ms (`settle`). Discovery's `account_policy` says per start and per item whether the list decides (`account`), 0.16.0's shared record does (`shared`: `workshop.account` "off", or "auto" when the list cannot be read) or the Workshop packages are left as they are (`withheld`: "required" when it cannot be read); a switched-off or unlisted item is withdrawn with a rollback copy, and removal without one stays with 0.16.0's rules. Startup checks the journal before activating a fallback with the start's one reading, and writes the capability `account-subscriptions` (`status::Report::account_subscriptions`) only for a start that used the list.

The bootstrap updater's public interfaces are `include/nl/loader_update.h`, `include/nl/update_files.h`, and `include/nl/update_http.h`. `src/loader_update.cpp` authenticates the release policy, checks offers and selects startup behavior. `src/update_json.h` and `src/update_journal.cpp` validate private state and installer receipts. `src/update_files.cpp` stages, swaps and restores against a file interface; the journal records the source of the approved files (`package` or `github`, [ADR 0323](../../docs/decisions/0323-the-loader-update-delivered-with-the-rtx-package.md)), and `github_preferred()` decides between the two sources' offers. `src/update_disk.cpp` implements it and its process locks on Windows. `src/update_http.cpp` binds System32 WinHTTP when a click asks for the release record; `available()` loads nothing. [ADR 0317](../../docs/decisions/0317-the-loader-updates-itself.md)
