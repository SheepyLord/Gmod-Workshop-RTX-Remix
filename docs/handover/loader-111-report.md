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

## Verification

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
- Full release checks and game evidence are recorded below as they finish.

## Release boundary

The [release checklist](../releases/README.md) applies. A rehearsal must never be bundled.
A release tag creates the signed release through the repository workflow. The published archive and
both DLLs must be checked again, including the unpacked files and the public and dev game copies,
before making it latest. Verify that the signed history includes 1.0.4, 1.0.5 and 1.1.0.
Afterward import the verified signed release pair and its update record, refresh the offer and
the translated update summary, and validate the resulting RTX package before distribution.
Do not replace the active signed offer with locally built files.
