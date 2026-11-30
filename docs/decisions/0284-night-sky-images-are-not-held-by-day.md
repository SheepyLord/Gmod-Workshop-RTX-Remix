# 0284. Night sky images are not held by day

Accepted 2026-11-30, the user's "When finished, please proceed to the publish step". Performance round 1, candidate C of
[the baseline's list](../handover/perf-round-1-baseline.md), picked by the user on 2026-11-29. Coded by Codex (task R2), reviewed and measured by Claude.
Measured in the [report](../handover/perf-round-1-report.md).

## Context

The four night sky images (stars, constellations, galaxy, nebula; ADR 0227, and ADR 0271 for the Enhanced sky) were
loaded at the first frame and kept for the session: 268 MB at 8192 pixels on the high tier, 67 MB at 4096 on the low
tier, at noon as at midnight.

## Decision

Runtime patch `0126-Release-night-sky-images-in-daylight.patch`, for both skies, from the Sun's elevation and the
eclipse light of the frame being drawn:

- **Load ahead.** When the Sun is within about 2 degrees of the horizon, or sunlight falls to 4 % in an eclipse, the
  enabled layers are loaded one a frame. Before the shader can first show a star (the Sun about 1.15 degrees below
  the horizon, or 0.6 % sunlight) every remaining layer is loaded in that frame.
- **A jump loads at once.** When the hour is set straight into the night, all layers are loaded in the first night
  frame, so no frame is without its stars.
- **Release late.** After ten seconds of real time with the Sun above about 5 degrees and at least 8 % sunlight, the
  images are released. A fast clock or a scrub through the day does not load and release in turn.
- `rtx.atmosphere.starMapReleaseInDaylight` (True) is a live option; False keeps the images loaded as before. The
  Night sky editor's rule stays: a layer at brightness 0 is not loaded.

## Measured (PoC, RTX 5090, alternate launches with the option False and True)

| | Old | New |
|---|---|---|
| High tier at 13:00, material textures | 351 MB | 67 MB |
| High tier at 13:00, the driver's total | 6,208 MB | 5,939 MB |
| High tier at 23:00, material textures | 351 MB | 336 MB |
| 8 GB settings at 13:00, material textures | 137 MB | 55 MB |

- Switched inside one launch at 13:00 in the round's benchmark (2026-11-30): 268 MB of material textures on the high
  tier and 67 MB on the low tier, in each of the three scenes.
- The sky's picture is the same at every hour tested (13:00, 19:00, 20:00, 21:00, 23:00): differences of 0.08 to
  0.17 on the 0-255 scale at 4K, 0.015 to 0.032 in the sky region at the 8 GB settings. The first frame after a jump
  from noon to midnight shows the whole night sky.
- Loading costs frame time once: through a dusk one layer a frame, 21-38 ms each at 8192 and 5-10 ms at 4096; at a
  jump into the night one frame of 122-184 ms at 8192 and 29-44 ms at 4096. The existing loader reads the files on
  the thread that draws; a loader of its own was not built.

## Consequences

- By day the images cost nothing: 284 MB less on the high tier and 82 MB at the 8 GB settings.
- Every dusk has four slightly long frames, and a jump of the clock into the night one long frame. Both recover at
  once.
- A map that starts at night loads them at its start, as before.
