# 0290. The sky not shown gives its memory back

Accepted 2026-11-30, the user's "After the 4K run" (to merge once the 3840x2160 run was in). Performance round 2, candidate D of [round 1's baseline](../handover/perf-round-1-baseline.md), picked by the user on
2026-11-30. Coded by Codex (task R4), reviewed and measured by Claude. Measured in the [report](../handover/perf-round-2-report.md).

## Context

The Enhanced sky (ADR 0267, the default sky since 2026-11-26) holds 812 MB of targets at 3840x2160 and 396 MB at the
8 GB settings. After a switch to the Standard sky in the same session both skies kept their targets: 2.07 against
1.85 GB of targets at 4K in round 1's baseline. A 2048 raster sky probe (96 MiB) was also created while either
procedural sky was shown, which draws the sky itself.

## Decision

Runtime patch 0130, `rtx.atmosphere.releaseInactiveSky` (default True, a live option, also in the Remix menu's Sky
Tuning as "Release inactive sky resources"):

- The sky not shown releases its resources after 10 seconds of presented frames; switching back within that time
  cancels the release, and a long pause counts as one second. The next draw of that sky creates them again.
- Each sky allocates only when it is drawn: an Enhanced start allocates nothing of the Standard sky (an explicitly
  chosen Standard cloud debug view still may), and the reverse.
- Neither procedural sky creates the raster sky probe and its matte; the game's own sky, or the shader fallback,
  creates them when it needs them.
- What a release keeps: compiled shaders, the night sky's CPU data, the weather, the clock and the clouds' drift. The
  four night sky images stay under patch 0126's dusk and daylight rules.
- False is the earlier behaviour exactly, and can be set in a running game.

## Consequences

- A player who switches sky stops paying for both; every player of the RTX sky stops paying for the raster probe.
- A return shows what a switch already did: the switch is a camera cut that restarts the clouds' and the haze's
  history (Standard: the first sample counts less than 5 % after about 19 frames). One new thing: with the Enhanced
  sky's real stars (not the default night sky image), stars and the Milky Way are missing for five frames after a
  return to Enhanced at night, while the catalogue uploads again (offline, task R4); with the option off they are not.
- The measured memory per setting is in the [round 2 report](../handover/perf-round-2-report.md).
