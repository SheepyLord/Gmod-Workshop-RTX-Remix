# 0544. See-through particles are lit from a grid of their own

- **Status** Accepted 2026-12-24, in the round "alive".
- **Scope** runtime patch 0164. Package only.

## Context

Blended sprites get no shadow rays: hundreds may cover a pixel. They read the light of the volumetrics' froxels, which
stand still under the Enhanced sky because that sky has a haze of its own. So every blended sprite was black there,
and had 0.8 % of its light under the Standard sky (the gain of our fog).

## Decision

1. **Three boxes of 32 x 32 x 32 cells around the camera**, of 0.12, 0.48 and 1.92 m, anchored to the world, hold the
   light as spherical harmonics, so particles seen in mirrors and water are lit too.
2. **A cell gets samples only where particles are**: a shadow ray to the sun or moon, one to a lamp, one random ray to
   the sky or a surface, which takes one more shadow ray. 24,576 samples a frame, shared out; only cells that have no
   light yet do not wait for their turn.
3. **What is remembered is short.** The light of the shadow rays is kept for few samples and that of the random ray
   for more; a jump of the lights shortens both. A cell knows when it was filled and forgets after half a second, so
   new smoke never shows an old explosion.
4. **A particle is brighter on the lit side and glows against the light.** Frost and dirt that belong to a glass take
   the same light; marks on clear glass and sprites that only glow keep the look they had.

## Consequences

- The look of all smoke, fire smoke and dust under the default sky changes, from black to lit.
- 5 MB while such particles exist, nothing after a minute without them, no work in a frame without them.
- What the vertices of a sprite say of its colour is no baked light: divided by its strongest channel dust from grass
  was neon yellow. The smoke of explosions gets a dull earth colour, and the dust of bullets one where the engine's
  guess at the ground is black or red; white, greys and coloured smoke stay (runtime patches 0196 and 0199).
- Ten pictures of the base game's smoke and spray were filed as decals until
  [0571](0571-smoke-and-spray-are-sprites.md).
- Sprites have to be filed as particles (`rtx.particleTextures`); the companion does so for what is drawn as sprites,
  beams and emitters, within two seconds of the first draw.

## Alternatives considered

- **The froxels at a low resolution**: they hold neither sky nor bounced light, exist only where the camera looks
  (none in mirrors), and switching them on and off rebuilds shaders
  ([0527](0527-options-compiled-into-the-path-tracing-shaders.md)).
