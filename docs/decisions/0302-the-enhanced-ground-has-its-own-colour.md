# 0302: The Enhanced sky's ground has its own colour, near the sky's by default

- Status: Accepted 2026-12-01. The user chose "Natural ground colour" from the choices below, then, shown five
  candidates in the PoC: "Make a near-sky color for me, with a new setting to adjust", and "Merge and publish".
- Follows [ADR 0300](0300-the-enhanced-ground-seen-through-glass.md), whose open item ("the ground level under a
  roof") this replaces: measured, that item was not what made the windows look flat. Extends
  [ADR 0272](0272-the-enhanced-sky-below-the-horizon.md)'s ground, which it does not otherwise change.
- Runtime patch 0136 and the companion's Enhanced sky editor. No loader (`winmm.dll`) change.
- Report: [sky-glass-report.md](../handover/sky-glass-report.md), "The ground's colour".

## Context

- **What the windows show.** With No horizon off, the Enhanced sky ends a ray below the planet's limb on one even
  plain, the library's Lambertian ground of albedo `rtx.atmosphere.numos.groundAlbedo` (0.3, a single grey value),
  lit by the sun, the moons and the sky. Seen from eye height, almost all of the visible plain lies within a few
  hundred metres, where its cloud shadow is the one under the eye (ADR 0272 holds the far ground's key light to it as
  well), so through the windows of a house with no land around it the plain is one flat colour: near white in sun,
  slate blue under a cloud's shadow. From a height (past a map's edge) the grey plain reads as a salt flat.
- **Not the ground level.** On Atmospheric House the library's ground level is the house's roof, which puts the
  plain at the eye; ADR 0300 named that as the open cause. Measured in the PoC, the open window with that level and
  with a level fixed under the floor differ by about one level of 255 (mean absolute difference 1.0 to 1.5, in two
  launches and two views): the plain looks the same from 0 or 2.5 m above it. Changing the level would change nothing
  the player sees.
- **The user's choices** (2026-12-01): of leaving it, the sky below on maps that float, or a natural colour, "Natural
  ground colour". Shown grey, grassland (0.14, 0.16, 0.08), meadow, dry field and earth from Atmospheric House's window
  and over gm_flatgrass's edge: a colour near the sky's, with a setting to adjust it.

## Decision

- A runtime option, **`rtx.atmosphere.numos.groundColor`** (three channels, linear albedo, each held to 0 to 1),
  colours that plain wherever it is drawn: past a map's edge, through window glass, in mirrors. The host carries it to
  the shaders in `NumosNightArgs::groundAlbedo` (the block grows from 96 to 112 bytes); `numosBareGround` takes it in
  place of the library's grey in the composite and on PSR misses.
- **The default is 0.16, 0.21, 0.28,** a pale blue-grey. It is the grey plain's light (over gm_flatgrass at noon,
  partly cloudy) scaled per channel to the colour of the sky just above the horizon in the same picture, so the plain
  meets the horizon in the sky's own colour and the horizon line softens. The runtime and the companion share it.
- **A setting to adjust it:** **Ground colour** in the Enhanced sky editor's Light and mist section (RTX Remix tab,
  Sky and weather, Enhanced sky editor), a colour picker with an RGB box like the editor's other colours, saved as
  `nativeloader_sky_style_ground_color`. Like the other Light and mist settings it applies to every look and weather;
  the companion sends it with them. Its label and help are in the six languages.
- The library's own grey `groundAlbedo` still sets how much light the ground returns to the air (multiple scattering)
  and to cloud bases, and the ground of the library's sky for indirect light; the library stays unmodified.

## Alternatives

- **Change the library's `groundAlbedo`:** a single value, so grey stays grey; it also changes the air's multiple
  scattering and the cloud bases everywhere.
- **A ground level under the floor, or under the eye:** measured, no visible change (above).
- **A grassland default** (0.14, 0.16, 0.08, built first): reads as fields from the air, a pale olive sheet through a
  sunlit window. The user asked for a colour near the sky's; the grassland, meadow, dry field and earth values stay
  one setting away.
- **The sky below the horizon on maps that float:** the user chose a colour.

## Consequences

- The plain below the horizon is a pale blue-grey on every map where it shows, with the same lighting, shadows and
  haze; it reads as a calm plain under the sky and blends into the haze at the horizon. Players can choose any other
  colour in the editor.
- The light the plain gives back to the sky and clouds keeps the library's grey value, a small inconsistency (the
  plain reflects about two thirds of what the sky assumes).
- Cost: none measurable (one constant block read).
