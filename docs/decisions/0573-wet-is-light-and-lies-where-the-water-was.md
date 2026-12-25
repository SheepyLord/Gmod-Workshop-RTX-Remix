# 0573. Wet is light, and lies where the water was

- **Status** Accepted 2026-12-24, in the round "alive": the user's "make sure the wetting effect on models looks
  natural [...] The darken effect might not be necessary since most character doesn't look good in this state. Better
  transition and partial wet effect is needed."
- **Scope** runtime patches 0195 and 0200, `rtx_wet_api.h` version 2. Package only. Supersedes the look of
  [0548](0548-wet-things.md) for people and things; its interface goes on.

## Context

One amount counted for a whole draw. Real soaked cloth lets light through to the dark behind it, and painted that way
white cloth lost a third of its light: everything turned grey. Threads of water ran down through eyes and mouth. The
film mirrored three times what water does. Patterns measured themselves by each triangle's texture and drew the
triangles.

## Decision

1. **A thing has a material** (skin, cloth, hair, hard, raw) **and up to 16 places**, capsules that move with its
   bones. The callers say how wet and where, the renderer how it looks.
2. **A colour keeps its brightness**; its weaker channels give way a little. Wet cloth may lose 7 % of its light.
3. **The film is structured light**: strands and folds along the way down, whose crests mirror more, never an even
   gloss; thickest at the line up to which somebody stood in the water.
4. **Drops are lenses** of 2 to 6 mm in cells of the texture, so they stick to the skin. One that runs gives its
   motion to the surface's, or the upscaler keeps a picture of it wherever it has been. None on eyes or mouth.
5. **Nothing jumps between two triangles**: patterns go over from one scale of the texture to the next.
6. **Under water nobody is wet.** On metal the film is a coat and keeps four fifths of its roughness.
7. **Four numbers for the player**: `rtx.gmod.wetStrength`, `wetLight`, `wetDrops` and `wetDarkness` (0).

## Consequences

- Callers of version 1 go on working. A dry draw costs one bit test.
- White cloth shows least, because it may not get darker. Bare pale skin in the open shade shows wet by its drops
  alone, and in the noon sun one hardly sees how deep somebody stood.

## Alternatives considered

- **Darkening by the physics of soaked cloth**: true, and it makes painted characters grey. It is a slider, at 0.
  **One more mirror over everything**: a veil in a white room. **Patterns in the bones' space**: they swim over skirts
  and hair.
