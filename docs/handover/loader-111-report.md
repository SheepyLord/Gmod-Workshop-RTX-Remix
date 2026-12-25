# Loader 1.1.1 release candidate

25 December 2026 · Codex · `codex/issue57-reshade` from `e2dabe5b5`

The player requested both [issue 57](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/57)
fixes and approved the five previously held loader changes subject to review and testing.
The [approved reply](https://github.com/SheepyLord/Gmod-Workshop-RTX-Remix/issues/57#issuecomment-8076433115)
was posted once. The issue stays open for feedback.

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
- [Release notes](../releases/v1.1.1.md) cover both installation and manual upgrades. The current
  Workshop update offer and live release link still refer to the previous signed release. The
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

## Release boundary

The [release checklist](../releases/README.md) applies. A rehearsal must never be bundled.
A release tag creates the signed release through the repository workflow. The published archive and
both DLLs must be checked again, including the unpacked files and the public and dev game copies,
before making it latest. Verify that the signed history includes 1.0.4, 1.0.5 and 1.1.0.
Afterward import the verified signed release pair and its update record, refresh the offer and
the translated update summary, and validate the resulting RTX package before distribution.
Do not replace the active signed offer with locally built files.
