# 0300: The Enhanced ground seen through glass: reflection clouds only in front of it

- Status: Accepted 2026-12-01 (the user's report, then their "Merge and publish" after the PoC's before and after).
- The user, from their field game on Atmospheric House RTX (Workshop 3849340171, the project's remaster of map
  2842137749), the Enhanced sky with No horizon off: "horizon below part has render error when reviewed through
  window". Their screenshot: through the lower panes of a window, the ground below the horizon was a dark grey and
  black blotchy surface under a hard line at the horizon; the sky above looked right.
- Runtime patch 0135. No loader (`winmm.dll`) change, no companion change. Extends
  [ADR 0272](0272-the-enhanced-sky-below-the-horizon.md); supersedes nothing.
- Report: [sky-glass-report.md](../handover/sky-glass-report.md).

## Context

- **Two paths to the same ground.** With No horizon off, a ray that leaves the scene below the planet's limb ends on
  the library's lit ground (ADR 0272). A camera ray gets it in the composite: the ground, then the screen clouds,
  clipped at the ground's distance (`numosCloudDepthVisibility`), then the air. A ray that first passes window glass
  or meets a mirror (a PSR path) gets it in the G-buffer (`numosPsrSky`, patch 0120): the ground, the far air, then
  the reflection cloud dome ("Fast Cloud Reflections", 256 by 256 over the sphere) laid over the ground whole.
- **The dome has no depth.** It is baked from the camera; in a downward direction it holds whatever the library's
  march met there. With the camera above its ground the march stops at the planet, so the lower half is clear unless
  a deck lies below the camera, and then it lies in front of the ground.
- **A ground level above the camera.** The library measures its ground level with rays straight down from 4 km above
  the camera and takes a low quantile of the hits. Atmospheric House is a house in a void: every hit is its roof. The
  camera indoors is then below the ground level: the sky's ground sits at the eye (its altitude is clamped at zero),
  and the cloud frame's planet surface is above the camera, so the dome's march for a downward direction does not
  stop at the planet and finds the cloud deck on its far side. The PSR path drew that deck over the ground: the
  blotches. The camera's composite clipped the same clouds at the ground and never showed them.
- **Measured in the PoC** (the field's own package, `0.0.0-dev.20261202015459+5d5b27a2`, runtime 0134), the
  corridor's window at noon, partly cloudy: through the glass the blotches; the window open (`ahrtx_window_glass 0`) a
  flat ground with none; the dome switched off (`rtx.atmosphere.numos.cloudSecondaryLutEnable`) no blotches, and
  no clouds in the sky's reflections either; a fixed ground level under the floor
  (`rtx.atmosphere.numos.groundLevelAuto` off) no blotches, glass and open alike. No horizon draws the opposite side's
  clouds below the horizon by design (ADR 0272) and is not affected.

## Decision

The PSR path lays the dome over the ground only where a cloud layer lies between the ray's origin and the ground: a
layer counts where its base is below the origin and its top above the ground (heights in the cloud frame), faded
across 50 m so flying through a base does not switch clouds below on at once, and nothing counts while the ground lies
at the origin. `numos_ground_clouds.h` holds the rule for the shader and the fork's `test_numos_ground_clouds`,
which this repository's gate also builds and runs. A camera below the decks (every ordinary view) sees the ground
through glass as it sees it through an open window; a camera above a deck, or in a ground fog sheet, still sees the
dome's clouds over the ground.

## Alternatives

- **Switch the dome off below the horizon.** Loses the clouds a camera above a deck sees below it.
- **Mirror the dome's upper half.** Clouds below a camera that sits under them are wrong in every case.
- **Change the library's dome bake or its ground probes.** The library stays unmodified (ADR 0272); the host decides
  what it draws over its own ground, as the composite does.
- **Fix the ground level only.** A ground level under the floor removes the through-planet clouds in this map, but the
  PSR path would still lay depthless clouds over the ground wherever the cloud frame and the ground disagree (a cloud
  vertical offset above the camera does the same). See Consequences for the ground level itself.

## Consequences

- Through glass and mirrors the ground below the horizon matches the camera's own view of it; reflections and
  transmission above the horizon are unchanged. Cost: a few instructions per PSR miss below the limb, one dome sample
  fewer where no layer counts.
- **Open: the ground level under a roof.** On maps like Atmospheric House the camera indoors stays below the
  measured ground level, so the ground below the horizon lies at the eye in both views: one flat colour, the light of
  the cloud shadow under the player, bright when the sun reaches the house and slate blue when a cloud's shadow covers
  it. With a ground level under the floor the same windows show a ground plane. Changing how the host settles the
  ground level under a roof is a separate decision for the user.
- Indirect light from below the horizon (the library's own `evalSkyRadiance` for diffuse rays) still takes the dome
  over the library's ground; it is light, not a picture, and left as it is.
- The Standard sky has its own lower half through glass (its dome's horizon row smeared downward, by its design); not
  changed here.
