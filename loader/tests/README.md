# loader/tests/ (`nl_tests`)

Unit tests for [`nl_core`](../core/README.md), registered with CTest and run by
[`tools/build.ps1`](../../tools/build.ps1.md). No third-party test framework: `nl_test.h` is a small
self-registering harness. M1's proxy tests compile `test_main.cpp` too, so keep both files
backward compatible.

ADR 0312 adds directory listing and journal parse coverage in `test_fs.cpp` and `test_journal.cpp`.
`test_fs.cpp` also checks bounded directory snapshots, short-circuit inventory reads, parent pins
and a write-only extraction handle through publication. The `review:` cases in `test_deploy.cpp`
exercise namespace changes at the mutation boundary, occupied and unverifiable directory claims,
failed repair and publication, and link protection through replanning. The fallback stream-size
case passes the real discovery index and delivers fewer bytes only during extraction.
`test_deploy.cpp` checks whole-folder reuse, private hard links, direct checks during writes, free-space
fallbacks, archive integrity and rollback. `nl_tests_faults_reuse` interrupts both kinds of update and
their recovery. `fault_host.cpp` also records link operation numbers and simulates a refused hard link
for the process-kill tests. [Fault scenarios](deploy_faults.py.md)

R7-B adds ten `test_evidence.cpp` exit cases: concrete/generic status precedence, fatal zero
exits, recent commit inference and CSV fallback, clean silence, archived JSON, next-start reuse,
stale/different/edited markers, malformed metadata and retention of edited reports. Existing
R6 evidence cases continue to cover bounded copying and original-source preservation.

| File | Purpose |
|---|---|
| `test_game.cpp` | In `nl_tests`, identifies both 64-bit image paths, candidate process names and the 32-bit root game with mixed case, separators and a drive root. Rejects lookalike folders and checks installed-layout selection with neither, either or both executables present. |
| `test_performance.cpp` | R6 tiers: required RTX models, laptops, exact byte thresholds, unknown names, multi-adapter selection, overrides and interface I2 JSON |
| `test_gpu_diagnostics.cpp` | R6 diagnostics preparation/no-op repeat, next_start once and re-arm without config edits, interrupted markers, concurrent claims and blocked parent paths |

| `test_memory.cpp` | R6 CSV columns/UTC/unavailable values, strict commit-warning boundaries, row/byte rotation, edited/foreign/locked files kept, interrupted receipt/rotation recovery, kernel counter smoke query and latest-only menu snapshot |
| `test_memory_profile.cpp` | R13 memory profiles: the smaller of VRAM and RAM with Windows' reported sizes and the inclusive limits, budgets from the measured memory, unread sizes, the config override at most the measured memory, status JSON, the D3D9-only layer and config values |
| `test_evidence.cpp` | Previous-session classifications and optional/malformed runtime JSON, complete log preservation before truncation, ASCII/UTF-16 OOM strings across dump chunks, previous-start filtering, legacy loader record fallback, locked files, copy/retention bounds, user-edited archives and empty-start timing |
| `CMakeLists.txt` | Builds `nl_tests` and `nl_fault_host`; registers the CTests `nl_tests` (everything but the exhaustive fault cases), `nl_tests_faults_upgrade`, `nl_tests_faults_other`, `nl_tests_faults_errors`, `nl_tests_faults_unsubscribe`, `nl_tests_faults_legacy`, `nl_tests_faults_legacy_stock` (one each, so they run in parallel) and `nl_deploy_faults` |
| `nl_test.h` | Harness: `TEST_CASE("name") { ... }`, `CHECK(expr)` (record and continue), `REQUIRE(expr)` (record and end the case), `CHECK_THROWS_AS(expr, type)`, `scratch_dir(name)` |
| `test_main.cpp` | Runner: runs every case, those whose name contains the first argument, or, with `--skip=<text>`, all but those; prints `ok`/`FAIL` per case; exit code 0 only if at least one case ran and none failed. Also defines `scratch_dir` |
| `gma_fixture.h` | Builds synthetic GMAD archives independently of the reader (versions, CRC on or off, custom sizes and CRCs, trailing bytes) |
| `test_crc32.cpp` | CRC-32 check values and incremental updates |
| `test_gma.cpp` | GMA reader: fields and offsets, versions 1-3, every truncation of header and index, bad identifiers, versions, names and sizes, limits, verify (damage, zero CRCs, optional CRC trailer, partial trailers, trailing data, every truncation of the contents), container detection, files on disk, one-pass `extract` (wanted files only, a CRC failure stops before `end()`) |
| `test_json.cpp` | JSON: quoting (escapes, UTF-8 kept or replaced); the strict parser (values, document order, escapes and surrogate pairs, int64 boundaries, 33 inputs strict JSON forbids, every limit, round trip with `quote`) |
| `test_lzma.cpp` | LZMA: header parsing and rejection, decoding in chunks of 1 to 64 bytes, known and unknown sizes, wrong declared sizes, every truncation, trailing bytes, corruption, GMod's footer (accepted only when exact), decoded bytes delivered before later damage, `open_archive` on wrapped files. The small test stream is embedded as hex, made with Python's `lzma.compress(..., format=lzma.FORMAT_ALONE)` |
| `test_paths.cpp` | Path rules: safe paths, 40-odd escaping or aliasing paths refused, length limits, case-insensitive `within`, root areas |
| `test_dependencies.cpp` | Loader 0.3.0 (ADR 0024): module dependencies in the journal (written only when present, refused outside `garrysmod/lua/bin`), merged per module across packages, and carried by an RTX session's plan |
| `test_m5.cpp` | M5: manifest and journal fields for add-ons, data seeds, patch sets, overrides and session variables; pattern search and patching a loaded module; `config.cfg` parsing; the session-variable record and restore cycle; activation collecting the extras |
| `test_manifest.cpp` | Manifest schema 1: a complete manifest, defaults, 47 single-rule violations that must be refused (a non-ASCII path among them), cfg policy, SemVer precedence (the semver.org example) and invalid versions, `check_contents` (missing, resized, unlisted files; case); loader 0.3.0's `module_dependencies` (lua/bin `.dll` root files the package lists, no self, no repeats, the kind required) |
| `test_package.cpp` | Packages: load and read from a `.gma` and a development folder, `extract` from both, the manifest's SHA-256, refuse a missing or wrong manifest, refuse a folder with a junction inside (created with `mklink /J`) |
| `test_vdf.cpp` | KeyValues: blocks, comments, escapes, unquoted tokens, case-insensitive keys, later duplicates win, conditionals skipped, real `addonnomount.txt` / `appworkshop_4000.acf` shapes, unbalanced and over-deep input |
| `test_config.cpp` | config.json: full and minimal files, defaults allow nothing, 13 typos and unsafe values refused, loading from a game root, `allow.subscribed_content` (on by default) |
| `test_content.cpp` | Content-only packages (ADR 0027): GMod's Workshop whitelist as gmad has it, Remix mod data types, a PBR package (mod, and mod plus add-on) accepted, and a binary module, a runtime, a DLL in a mod, files GMod's Workshop refuses, `garrysmod/data` and session variables refused |
| `test_discovery.cpp` | Discovery on a fake Steam library: Workshop folder from the game's library and from `libraryfolders.vdf`, one candidate per allowlisted entry in precedence order, disabled / empty / ambiguous / legacy / missing items, `appworkshop_4000.acf` details, unsubscribed items told apart from downloads and updates (ADR 0025), content-only candidates from the subscriptions in item order (an ordinary add-on, two archives, a legacy item and a disabled one left out; deployed ones kept with their state; the off switch; ADR 0027). R19 (ADR 0111): `subscribedby`'s rules (account ids, `"0"`, empty, malformed); installed is not subscribed (a `DownloadUGC` item without `subscribedby`, `"0"`, no details entry, a value Steam does not write, one still downloading); deployed ones no longer subscribed removed with the reason; the allowlist unaffected; a missing, broken and detail-less record adding nothing and keeping what is deployed |
| `test_reshade.cpp` | ReShade in RTX sessions (ADR 0028): the layer manifest's name and library, the plan for every `remix.reshade` mode with and without a game ReShade or settings of the RTX sessions' own, `[INSTALL] BasePath` refused, the migration of a setup-written and a ReShade-saved `ReShade.ini` (paths made absolute, defaults written out, presets named apart), what counts as a preset, `prepare` in a scratch game folder (copied once, kept later, the game's files unchanged), fresh settings, the manifest section and kind, the journal record and `remix.reshade` in `config.json` |
| `test_planner.cpp` | Planner rules: problems, `requires_loader`, the disabled switch, shadowing by precedence, fallback past a broken copy, one runtime, root overlaps, `remix.enabled`, content-only candidates (a runtime from a subscription skipped with how to allowlist it, ADR 0027) |
| `test_sha256.cpp` | SHA-256: the FIPS 180-4 example values (one million `a` included), updates in pieces, a finished hash refuses further use |
| `test_fs.cpp` | `nl::fs`: stat, hashes, atomic writes replacing a stale temporary file, paths over 400 characters, `Counting` and a failing hook, junctions refused and removed without being followed |
| `test_journal.cpp` | Journal schema 1: round trip of every field, "no hold" versus an empty hold, 17 invalid, unsafe or out-of-bounds journals refused, the loader's own paths longer than a package path accepted (up to 4,096 bytes), save and load in a game folder |
| `test_deploy.cpp` | The deployer on fake game folders: first deployment and the no-op re-run, upgrade, rollback with hold and back, retirement of the oldest generation, removing every package and rolling back, foreign and adopted files, a file adopted and later put back by the loader across a rollback, changed files, create-only, fallback past a package that fails its SHA-256, a read-only retired file, the hold ending and not lifted by a broken package, rollback after a re-placed missing file, recovery that retires a stranded copy and keeps a stranger's file, junctions (also one swapped in for a loader folder later), dry run, the lock, an invalid journal, uninstall back to the original folder, packages of unsubscribed Workshop items deleted with no rollback copy (ADR 0025). R19: a reinstall over an original an uninstall left, and over a taken changed-copy place (M5); uninstall keeping a read-only file listed across runs (NLCORE-01); no staged bytes left by a package that fails its SHA-256 (NLCORE-02); a file in a package's way changed during extraction (NLCORE-03); rollback with a shared root file missing or changed (NLCORE-04); declared sizes that would wrap the free-space check (NLCORE-05); through `nl::startup::prepare`, content only from subscriptions, removed when no longer subscribed, kept when the record cannot be read (ADR 0111). The `deploy faults:` cases interrupt (an exception nothing catches) or fail every change of a first deployment, an upgrade, a rollback, an uninstall and an unsubscribe, some recoveries interrupted too, and require exactly the old or the new state afterwards; they use `FastDisk`, a file system without flushes |
| `test_activate.cpp` | `activate::plan`: a deployed runtime loads with no layers and leaves config discovery alone, layers go below the user's root conf in order, as short copies of the package's files whatever its payload folder (ADR 0036), with `use_sources` putting a source back for a copy not written, the user's own environment wins, launch arguments the user passed are not repeated (case-insensitive, quoted), no runtime deployed and `remix.enabled` false are both inactive |
| `test_cmdline.cpp` | Token/getter decoding, synthetic descriptor validation, lengths/capacity bounds, failed/partial-write rollback and scoped restoration |
| `cmdline_host.cpp` | Separate CTest process `nl_cmdline_roundtrip`: real kernelbase W/A and PEB swap, updated lengths, then exact explicit and scoped restoration; includes original quoted/Unicode arguments |
| `test_version.cpp` | `nl::version()` matches the CMake project version |
| `legacy_fixture.h` | Generated inert PE export fixture shared by migration and deployment tests, and a synthetic depot for stock restoration: stock, launcher and build-anchor bytes for three paths of the built-in catalog, with the catalog that trusts them; no game code or bytes |
| `test_legacy_detect.cpp` | PE32/PE32+ exports, sparse/page-boundary reads, aliases, malformed mappings and link refusal; below a game root, a junctioned root accepted and linked entries refused |
| `test_legacy_migrate.cpp` | Prior-runtime detection, protected files, exact journal exceptions, ownership exclusions and backup collisions; links left in place (Mount HL2 RTX's linked folders, a junctioned add-on root), linked runtime entries, a junctioned game root, `.`/`..` in recovery sources; stock restoration over the synthetic catalog (backup_patches, `.bak` and explicit sources, the manifest's sources, another build and unknown edits leaving every depot file, a copy that does not verify, a catalog that may not widen `step_path`). test_deploy.cpp additionally tests migration/uninstall, adopted legacy files, links, junctioned roots, an unplannable migration, a missing stock copy, the check before each migration move, and every interrupted/failed filesystem operation with and without stock restoration |
| `test_startup.cpp` | Keep-last-good source decisions, explicit removals/Workshop disable/unsubscribe, which removed packages lose their rollback copy, absent/disabled/invalid config, invalid journal and contention with/without pending transaction; late staging failure versus CLI behavior is also covered in `test_deploy.cpp` |
| `test_status.cpp` | Status JSON schema/content, user layers and fallback details, the exact active-outcome text the companion guard's local RTX-start check reads (ADR 0056), atomic replacement and selective uninstall cleanup; R19: the RTX session marker seen by attributes, listing and the C++ library while held, its token read with full sharing, never deleted, replaced or cleared by others, gone when its handle closes, and a leftover removed by a start without RTX and by uninstall |
| `fault_host.cpp` | `nl_fault_host`, test-only: one deployer command (`apply`, `rollback`, `uninstall`, `recover`) that ends itself before change N (`--kill-at N`, exit 99) or fails it (`--fail-at N`) |
| `deploy_faults.py` | CTest `nl_deploy_faults`: kills `nl_fault_host` before every change of the same four scenarios on the real file system ([doc](deploy_faults.py.md)) |

Scratch files: call `nl::test::scratch_dir("name")`, which returns a fresh folder beside the test
executable (in the build tree, never the system temp folder: AGENTS.md rule 9), and delete it at the
end of the case. Close every file first; Windows will not delete open files.

Run directly to filter: `out\build\win64-debug\loader\tests\nl_tests.exe gma`, or everything but the
slow cases: `nl_tests.exe "--skip=deploy faults:"`.

To add tests, create `test_<area>.cpp`, add it to `CMakeLists.txt` and to this table.

`test_game_claim.cpp` checks the decision with matching, foreign, reused, exited and unknown identities. `test_processor_set.cpp` checks cache and core ranking, processor groups and the Windows CPU-set call boundary. The schema and launch-option cases are in `test_config.cpp` and `test_activate.cpp`.

The signing and recipe tests are `test_signatures.cpp` and `test_render_recipes.cpp`. `nl_tests` links the fixture table from `keys/test_keys.inc` and signs with the unprotected fixture in `keys/test-only.json`. `nl_release_policy_tests` builds the same signature tests with release-only trust. [Test keys](keys/README.md)

`check_enrollment.cpp` checks every project row, including development rows in tagged CI. `test_unusable_keys.cpp` links a deliberately unusable point beside a valid fixture and exercises co-signature recovery. `test_patch_pages.cpp` uses private pages and test-only fault injection to check unreadable ranges, differently protected pages, rollback and flush/restore errors. The signature suite also checks wiping on allocation release and a positive release-purpose signature. The recipe suite exercises condition parsing, shared file reads, ownership and pinned-path semantics.

The test runner compiles its own copy of `../core/src/package.cpp` with `NL_TEST_HOOKS` so
`test_package.cpp` can exercise entry-count and depth limits on small directories. The
production reader uses fixed bounds.

`test_account_subscriptions.cpp` covers app and item identity, values a later Steam may add (ignored), an unclear entry that makes only its item unknown, malformed VDF, missing and oversized files, unreadable files, a link in place of the list and a junction above it, the bounded re-read of a list that changed, the three `workshop.account` values in config and in discovery (auto, required, off; not listed withdrawn with a rollback copy), the capability written only for a start that used the account's list, and a Workshop folder that cannot be inspected (denied by its ACL) not stopping the account's read. The older shared-record discovery cases exercise the explicit off setting.
