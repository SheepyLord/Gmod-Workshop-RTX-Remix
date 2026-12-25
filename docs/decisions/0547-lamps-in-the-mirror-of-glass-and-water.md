# 0547. Lamps in the mirror of glass and water, and glints on glass

- **Status** Accepted 2026-12-24, in the round "alive".
- **Scope** runtime patch 0167. Package only.

## Context

Lamps, map lights and flashlights are no geometry, so no mirrored ray ever showed them: a window at night had no lamp
in it. And a ray that has to meet the sun's disc in the rounding of an edge flickers or shows nothing, although the
bright lines along edges are what one reads broken glass by.

## Decision

1. **A ray that glass or water has mirrored shows the lamps it passes before it meets a surface**, the sixteen that
   light the eye's place most, each at least as wide as a pixel sees and never larger than a lamp. That ray was traced
   anyway: no ray more, no noise, exact shadows. (A light with a wide ball for soft shadows, as the package's
   flashlight, would be a glowing ball a metre wide and show through walls.)
2. **The sun and lamps on closed bodies of glass are computed.** Cracks get the glare of an uneven surface. Smooth
   faces get a narrow one, which swells of 9 to 22 cm in the glass break into streaks: a wide one turned whole pieces
   white, like paper.
3. **A narrow side whose corner normals lean is shaded as a thread of glass**, which gathers light from behind and
   glows a little to all sides; without that glow a lit edge was a dim line and its white chips were a row of
   stitches.
4. **One shadow ray to the sun and one to the brightest lamp, only where a highlight is.**

## Consequences

- Lamps, map lights and the flashlight stand in windows and in water, hidden exactly where a wall is in front.
- Mirrors of opaque things show no lamps, as before.
- In the sun the rims of glass are green, not chalk (runtime patch 0180).
- Ray Reconstruction hands over negative numbers beside a glaring highlight; beyond -1 they were black dots in a
  lamp's mirror image. They end at -1 now (runtime patch 0182).

## Alternatives considered

- **Mirrors of opaque things, too**: there a ball of light would hang where one sees none when looking directly.
- **Glints from the size of a triangle alone**: long thin triangles of a face lit up as stars.
