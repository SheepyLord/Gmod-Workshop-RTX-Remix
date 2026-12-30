# 0682. The G-buffer passes end before the clouds begin

- **Status** Proposed 2026-12-30. Changes point 6 of [ADR 0527](0527-options-compiled-into-the-path-tracing-shaders.md) for one place.
- **Scope** Runtime patch 0260; `rtx.overlapPasses`.

## Context

- Since ADR 0527 the Enhanced sky's haze and clouds are recorded right behind the G-buffer passes and run beside the path tracing. That saved time.
- On 30 December renderers that differed only in code that did not run there took 10.2 or 11.0 ms for the same view: the shore of gm_construct with surf,
  3840 x 2160, DLSS Performance, RTX 5090. Each build was always one or the other. The first suspects, the blur of rough glass and the simulated smoke, were not
  the cause: a few instructions more or less in a shader decided it.
- No pass was longer, the card was 98 % busy in both states, and the pass timer hid most of the difference.

## Decision

A memory barrier of all stages and all accesses stands behind the G-buffer passes. Bit 8 of `rtx.overlapPasses`, off by default, leaves it out for
tests: 2147483639 is the new default, 2147483647 the old one.

It is measured, not understood. It was found by chance: a wait put round one pass for a test ended the slow state for the rest of the session. Waits at one place
after the other then showed which of them counts.

## What was measured

Same view, fresh start, medians of frames 40 to 62 seconds after it, the pass timer off.

| | frame |
|---|---|
| A renderer of the slow kind | 10.93 to 11.11 ms |
| The same with the barrier | 10.22, 10.28, 10.22, 10.26 ms |
| The barrier switched off in that session, and on again | 10.97, then 10.29 ms |
| A renderer of the fast kind | 10.20 to 10.29 ms |

In another copy of the game, 6 seconds each, three pairs in turns, medians:

| 3840 x 2160 | without the barrier | with it | the pairs differ by |
|---|---|---|---|
| The shore with surf | 10.60, 10.44, 10.38 ms | 9.83, 9.89, 9.94 ms | -0.77, -0.55, -0.44 ms |
| Mostly sky with clouds | 8.17, 8.22, 8.24 ms | 8.17, 8.20, 8.36 ms | 0.00, -0.02, +0.12 ms |
| Dry land, no water in view | 8.78, 8.68, 8.77 ms | 8.64, 9.02, 8.83 ms | -0.14, +0.34, +0.06 ms |

Dry land scatters too much there, so a second start changed the option every three seconds, without, with, with, without, and so on. Each group of four gives one
difference; the mean of the groups and its standard error:

| 3840 x 2160, unless said otherwise | without the barrier | with it | difference |
|---|---|---|---|
| The shore with surf, 4 groups | 10.42 ms | 10.19 ms | -0.24 +- 0.01 ms |
| Mostly sky with clouds, 6 groups | 8.31 ms | 8.31 ms | 0.00 +- 0.01 ms |
| Dry land, no water in view, 6 groups | 8.69 ms | 8.64 ms | -0.05 +- 0.04 ms |
| 1920 x 1080: the shore, 4 groups | 4.67 ms | 4.50 ms | -0.17 +- 0.01 ms |
| 1920 x 1080: mostly sky, 6 groups | 3.67 ms | 3.65 ms | -0.02 +- 0.01 ms |
| 1920 x 1080: dry land, 6 groups | 3.85 ms | 3.80 ms | -0.05 +- 0.02 ms |

On dry land at 4K the slow state came and went by itself: in the first three groups the frame took 0.15 ms more without the barrier, in the last three 0.04 ms less.

Only the full barrier helps. Shader stages alone, all stages with shader accesses, and shaders with transfers stayed at 10.97 to 11.10 ms. A wait behind the cloud
pass, before the PSR pass or around Ray Reconstruction did nothing, and neither did Reflex switched off. What the driver does at that place is not known.

## Consequences

- Frame times of two renderers can be compared again without a throw of dice between them.
- The clouds no longer overlap the end of the last G-buffer pass. Where the frame is in its fast state that costs up to 0.04 ms.
- Other cards and drivers were not measured.
