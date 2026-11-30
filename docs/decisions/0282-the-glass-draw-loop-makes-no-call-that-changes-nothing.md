# 0282. The glass draw loop makes no call that changes nothing

Accepted 2026-11-30, the user's "When finished, please proceed to the publish step". Performance round 1, candidate 5 of
[the baseline's list](../handover/perf-round-1-baseline.md), picked by the user on 2026-11-29. Written and measured by Claude.
Measured in the [report](../handover/perf-round-1-report.md).

## Context

`NLGlass.Draw` (G1, ADR 0070) draws every pane of the map from a hook each frame. It cost 2.1 ms of main-thread Lua
a frame on gm_csgoagency, which has 269 panes, and 0.2-0.4 ms on Modern House RTX; with the hook silenced the 99th
percentile of gm_csgoagency's frame time went from 24.6 to 21.0 ms. For every pane it called a pose function (a
validity test, the entity's position and angles, two comparisons), three vector methods for the view test and eight
state functions around the draw, most of them setting a value the pane before had already set.

## Decision

- The records are also kept in a dense array, walked with a numeric loop (a removed record's place goes to the last
  one; the order of panes never carried a meaning).
- The view test is plain arithmetic on the pane origin's numbers, kept beside the origin wherever it is set.
- `render.SetColorModulation`, `render.SetBlend` and `render.SetMaterial` are called only when a pane needs another
  value than the loop last set. One material object is kept per name, so that "the same material" is a raw
  comparison and no call.
- Every mesh is drawn with the same matrix, colour, alpha and material as before, the cracks with white, opaque and
  the frost material, and the loop leaves white and opaque as before. A record with neither a mesh nor cracks draws
  nothing and no longer pushes a matrix.
- The functions are looked up once a frame, not when the file loads: the render guard may have put its own in their
  place.
- The earlier loop stays in the file as `drawLegacy`, run while `NLGlass.DrawLegacy` is true (set from Lua, no
  console variable), to compare the two in one session. It can go once the round is accepted.

## Measured (PoC, gm_csgoagency, 1600x900, switched back and forth inside one launch)

- The hook in the lag report: 0.40-0.50 ms a frame (worst 5.9-9.6 ms) with the new loop, 2.33-2.72 ms (worst
  11.5-16.9 ms) with the earlier one. The main thread's CPU a frame: 8.3 against 11.2 ms.
- The frame's median does not get shorter there: the render thread limits that map. In the round's benchmark
  (2026-11-30, [report](../handover/perf-round-1-report.md)) the median moved by -0.43 to -0.02 ms at 1920x1080 and
  -0.39 to +0.53 ms at 3840x2160 against the earlier loop, round by round; at 1920x1080 the render thread did 0.23 ms
  more work a frame with the new loop, likely from the panes' new order (the same draws). The main thread saved
  1.9 ms a frame, and the 99th percentile was lower in seven of eight rounds, by up to 4.2 ms.
- The picture is the same: the two loops differ by 0.46-0.55 on the 0-255 scale, two captures of one loop by
  0.46-0.58.
- The harness's case `draw_state` runs both loops on panes of different colour, alpha and material, one of them
  cracked: the same meshes with the same state, fewer state calls, and a consistent array after a removal.

## Consequences

- 2 ms of main-thread time a frame back on a map with many panes, and fewer long frames; no shorter median where
  another thread limits the frame. A pane that stands still costs its pose test and, when drawn, a matrix push, a
  draw and a pop.
- What remains per pane is the pose test (the entity's position and angles each frame). A pane's entity can move, so
  it stays.
