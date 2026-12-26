# Loader 1.1.1

25 December 2026 · Codex · `codex/issue57-reshade` from `e2dabe5b5`

The player requested both [issue 57](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/57)
fixes and approved the five previously held loader changes subject to review and testing.
The [approved reply](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/57#issuecomment-8076433115)
was posted once. The issue stays open for feedback.

## Release verification

The player approved release on 26 December 2026 UTC and required Windows Defender on
all release content. The [tagged run](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/actions/runs/51878563049)
built [v1.1.1](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/releases/tag/v1.1.1)
from `7a8941c96`. The tagged job passed 64 native and 3,774 Python checks with 124 skips.
The published ZIP and symbols match the tagged build artifacts. The manual ZIP contains
the exact two standalone DLLs and the expected settings and README.

| Release file | SHA-256 |
|---|---|
| `gmod-native-loader-1.1.1+7a8941c9-symbols.zip` | `c180dd16637c6f08826b3b44a9acb7fec7a1895278566bf9b2246e474e54603f` |
| `gmod-native-loader-1.1.1+7a8941c9.zip` | `6cc7125f30bde98a9dcbb7dfaf8899d33adfb525a345ec63082541db37eb9f89` |
| `gmod-native-loader-1.1.1-winmm.dll` | `166b10f203fb204f1e4a6abf23d900775e809241c75a78e5e2a92bb28a401384` |
| `gmod-native-loader-1.1.1-wsock32.dll` | `5bc3cfa615a540d38f5ff5f4ae95fbb8442669e245bf5af692fe212dfa0b45de` |
| `loader-update.json` | `a189afddfa325296ca1240c9effb5e2ac9c7cc6ca52d9c7ca4f04d1912c5cdc0` |
| `loader-update.json.sig` | `58c1f7d84075a498c4155f4529779d56226dafb3cb3b15d65638249548f8cdc3` |

The release-tier reader validated the signature from `project-release-update-1`, sequence
`1798250019`, valid until 24 June 2027 at 01:53:39 UTC. The record retains 1.0.4, 1.0.5
and 1.1.0. The previous GitHub release listed the bundle alone, so the workflow continued
the signed 1.1.0 record from the RTX package.

The private `out/release111` receipts include `verified-release.json`, `av-published.json`,
`av-sources.json` and `av-ci-outputs.json`. Defender passed the six published assets, both
extracted ZIPs, release notes, source archives, their common 7,363 files, and the tagged
workflow artifacts. The post-download pass included a ten-minute wait with each downloaded
file marked with its own address. Public, dev and pinned x86-64 game tests used the verified
release DLLs. Only after these checks did the release become latest.

The update import uses these four published files unchanged. The package supplies the next
menu notice in English and six translations. The install choice stays with the player.
`out/release111` holds the package checks and per-launch evidence. The notes below describe
the earlier candidate checkpoints.

## Workshop delivery

[The Workshop item](https://steamcommunity.com/sharedfiles/filedetails/?id=3829070317) received
`0.0.0-dev.20261226020741+71f9ee86` from `84fdbdb06` on 2026-12-26 UTC.
The [change notes](https://steamcommunity.com/sharedfiles/filedetails/changelog/3829070317) contained all five entries. The title, description, preview
and visibility stayed the same. Steam published manifest `722292526221481205`.
The subscription download matched the archive used in the final games and Defender scan
(3,779,754,471 bytes, SHA-256 `b476e5350ae94bb12b57db2f71d2691b4f385cad1ec6a4d1401eb5db66786b01`).

- The final package gate passed 64 native and 3,880 Python tests with
  19 skipped. All 2,696 payloads matched their declared bytes. Defender checked
  the GMA, all 2,698 extracted files and the Workshop change note.
- The signed DLLs and package produced 578 passing checks over six launches on private
  copies. The public and dev builds were 27128702 and 27327625. The pinned x86-64 reference was
  27102206. Home opened the overlay, both the direct and nested textures rendered, the editor
  read archive-only textures and the character appeared in the public game.
- The public 1.1.0 installation kept its running DLLs until quit, then replaced both with the
  release's exact hashes. The next launch completed the startup trial. The final public and dev
  games ran on 1.1.1 with no further offer. All six sessions closed normally without Lua errors.
  Five uninstall checks verified 14,405 depot files with no mismatches.

Private evidence is under `out/release111` in the main checkout. See `game-qa/receipts/final-summary.json`,
`verified-package.json`, `av-workshop.json` and `steam-receipt.json`. The public release assets were
also downloaded anonymously and matched against the signed release. Keep issue 57 open for the
reporter's results.

## Scope

- [ADR 0592](../decisions/0592-reshade-startup-and-layer-observation.md) explains how the first
  launch discovers ReShade settings and how a Vulkan search override keeps the project layer.
  The startup report and the DLL observation are separate. The companion prints the observation
  for the same process only, and skips stale or inconsistent records.
- [ADR 0593](../decisions/0593-loader-stability-under-load.md) covers the five stability changes,
  including when an older helper may still require a manual upgrade. They were taken as a scoped
  delta from `loader-steady-start`. The busy-computer tests leave loader thread priorities alone.
- [ADR 0594](../decisions/0594-loader-test-texture-inputs.md) limits the GitHub loader job's LFS
  request to the tags its tests inspect. Signing and publication conditions are unchanged.
- [Release notes](../releases/v1.1.1.md) cover both installation and manual upgrades. During candidate tests the
  Workshop offer and live release link still referred to the previous signed release. The
  version bump requires all seven package source records to be refreshed even for unchanged
  code. The refresh imported four native images and retained three after image comparison.

## Enhancement storage and follow-up

[Issue 53](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/53) adds a paired
runtime and loader change after the first green
[ReShade and stability build](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/actions/runs/51856930275).
The integration worktree is `out/worktrees/issue53` from `adcebb02c`. Its
[storage decision](../decisions/0595-read-workshop-enhancements-in-place.md) covers the original
archive, old-reader behavior, ownership, activation and rollback.
[The new diagnosis](../decisions/0596-explain-unseen-vulkan-layers.md) concerns the reporter's
later test. No additional issue reply was posted.

- `out/issue53/build` records verification of 203 runtime patches, 730 shader declarations
  with zero mismatches and six focused Meson tests. The imported image matched the independent
  no-import build at 713,438,720 bytes. Its SHA-256 is
  `1260009699b505bf426ac61cd3b4e9a1149d08db42aefe483bf0514a5e2fe3ac`.
- The engine guard exposes only registered packets and DDS ranges. The editor preview and the
  native bridge still prefer physical edits. Tests cover the registered range boundaries,
  cache identity, refused keys and unchanged activation on both game layouts.
- The earlier results below belong to the first candidate. Use the combined candidate results
  before deciding whether to release. Do not change the signed offer as part of a candidate build.

### Combined testing, 25 December 2026

The first local package at `045d1b5b8` had 2,696 listed payloads. All matched their declared
digests. The development build check covered the development ZIP, both DLLs, the four
unpacked members and the combined GMA with 2,698 extracted files. Windows Defender
reported no detections. Local records under `out/issue53` include `integrated-checks.json`,
`av-loader01.json` and `av-gma01.json`. The signed 1.1.0 update and its record stayed
byte-identical.

**Full subscription set.** A blank game folder used an inert capability-bearing fixture
to isolate the deployment cost of the 48 real subscriptions. No field game was modified.
`assessment/full-comparison.json` and `assessment/full48-fast/receipts/live06-result.json`
record 40,003 direct members and 899 loose files. All 48 verification records were
recomputed independently. 1,294 member offsets were beyond 4 GiB. No selected member
appeared as a duplicate, a retired file or a backup. The direct layout took 216,892,649 bytes
including manifests and receipts instead of the previous 137,929,374,868 bytes.
The first check took 479.625 seconds. Repeats took 1.750 and 1.703 seconds with zero
changes and 48 verification hits. These are CLI measurements, independent of map loading.
The installed library has 178 large adopted files, so the fresh result is an upper bound.

**Upgrade trial.** A second isolated folder used the actual published core, Pool Day and
Robin. The previous runtime kept its loose layout. The new package retired all 139 large
duplicates. Allocation for those enhancements fell from 800,029,168 to 194,720 bytes
including records. The previous runtime and other changed files still need 717,787,136 bytes
for rollback. Counting that backup and the journal, the whole test installation used
81,244,272 fewer allocated bytes immediately. See `assessment/pair06/before.json` and
`assessment/pair06/after.json`. Results vary with previous versions and edits.

**Local checks.** The ordinary Release build passed all 64 native tests and 3,879
Python tests with 19 skips. See `standard-gate01.log`. The [candidate job](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/actions/workflows/build.yml?query=branch%3Acodex%2Fissue57-reshade)
must match the branch commit. The release-trust rehearsal, live game captures and the
direct-reader replay go under `out/issue53` in the primary checkout. Use the local
report and `game-qa/receipts` to distinguish a complete live run from a standalone probe.

**Safety.** The new reader checks a trailer only in the full verify operation.
Selective extraction retains all member CRC and manifest checks. The CRC suite covers
4,416 short alignments and tails and 40 split points around the GMAD input buffer size.
The migration fixture exercised 74 simulated interruptions and 92 recoveries. The
activation fixtures passed in both game layouts, including replacing a source after
startup, refusal, explicit off, legacy rollback and an unsubscribed item.

**Renderer lookup.** A standalone replay used the exact runtime header and the original
read-only file handles. All 34,571 texture ranges across 49 mod directories registered.
The replay resolved every DDS path and all 11,525 nested entries from the six USDZ archives.
It checked 260 sampled headers, a Unicode root, extended and short spellings, mixed case
and repeated file names. Three invalid registration cases were refused. The startup file
handles and source identities remained unchanged. See `reader-replay/checked.json`.
This is a path and range test. The live sessions separately test visible rendering.

### First public game trial and editor correction

The first unmodified control passed 66 checks, including a root-only profile with a
process-local Vulkan 6.9.1 install and a custom `VK_LAYER_PATH`. Home controlled the
packaged overlay in the menu and in `gm_construct`. Both archive-backed materials rendered
on the next launch and the NPC appeared. All 276 packet slices matched. The editor's
metadata checks failed because `file.Size` returned zero on both absent loose paths.
The editor now checks existence first. This keeps empty loose edits intact. The extended
test reproduced the failure before the correction and passed all four missing-size cases
afterward. See `out/issue53/ed-before-fix02.log`, `ed-after-fix02.log` and the rerun
under `game-qa`. The correction affects the editor Lua only. No loader or runtime DLL
needs replacement between these trials.

## ReShade and stability checkpoint

Evidence paths are relative to `out/issue57-next` in the primary checkout. Raw game logs stay local.

- The first focused run found a race in the new watcher test. After the writer barrier was reached
  the test could compare the same frozen snapshot before and after rollback without an intervening
  re-publication. The corrected test passed eight consecutive runs (`repeat01.log`).
- Review found that a kept profile could skip a second read of an unreadable INI. The loader now
  refuses the layer when it cannot rule out an explicit BasePath. The oversized-file regression
  covers both layouts. `focused03.log` passed all five checks, including both launch routes, the core,
  engine guard and the watcher.
- In a clean pointer-only checkout the old loader workflow produced six decompression errors. The
  corrected step retrieved only 34 objects from a local test endpoint. All 15 tag and water tests
  passed with those files. A missing download still fails that job. The worktree's
  `out/tmp/issue57-ci/results.json` records the simulation.
- The release-trust rehearsal (`tools/test.ps1 -Config Release -ReleaseTrust`) passed 64 native
  and 3,870 Python tests with 19 skipped (`trust-gate01.log`). The candidate ZIP used the ordinary
  development build. Windows Defender cleared that archive, both DLLs, all four unpacked files,
  and the separate integration package and its 2,698 unpacked files. The signed 1.1.0 record and
  its packaged files verified. An in-memory update history check retained 1.0.4, 1.0.5 and 1.1.0.
- Nine isolated game sessions passed 363 checks with 72 captures (`qa/summary.json`). The public,
  dev and older x86-64 references used builds 27128702, 27327625 and 27102206. On the public
  copy the reported package loaded ReShade from the root settings at first launch with two inherited
  Vulkan directories still visible. The current package retained edited settings. When the layer
  was deliberately filtered, the status said requested while the DLL observation and both images
  showed it absent. A separate standalone helper still produced a log. The private integration
  package printed the correct console observations in both the positive and blocked runs.
- All nine games quit normally, restored settings and had zero Lua errors. The first cleanup attempt
  compared against the rebuilt rehearsal and correctly refused a different binary. Using the staged
  test binaries restored the three copies. All 8,642 original depot files verified, and the standalone
  ReShade DLLs, profiles and presets kept their hashes.
- [The first manual GitHub run](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/actions/runs/51850871974)
  passed all native tests. Three Lua policy suites could not import the pinned LuaJIT build's generated
  `jit.vmdef` from the tools folder. Reproduced locally without a user Lua path. Staging that same table
  beside the executable under `lua/jit` and testing the import from `tools` passed the 19 affected Lua
  and workflow tests with no skips. Only checks and documentation changed after the local rehearsal.
  See [the candidate checks](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/actions/workflows/build.yml?query=branch%3Acodex%2Fissue57-reshade)
  for the latest result.

## Release procedure

The [release checklist](../releases/README.md) applies. A rehearsal must never be bundled.
A release tag creates the signed release through the repository workflow. The published archive and
both DLLs must be checked again, including the unpacked files and the public and dev game copies,
before making it latest. Verify that the signed history includes 1.0.4, 1.0.5 and 1.1.0.
Afterward import the verified signed release pair and its update record, refresh the offer and
the translated update summary, and validate the resulting RTX package before distribution.
Do not replace the active signed offer with locally built files.
