# 0556. The water's own light replaces the engine's fog under water

- **Status** Accepted 2026-12-24, in the round "alive".
- **Scope** runtime patches 0176 and 0178; RTX Water names the player's look (`rtx.gmod.water.scattering`,
  [0541](0541-what-a-body-does-in-the-water-is-found-part-by-part.md)) and has the slider **Light in the water**
  (`rtx.gmod.water.lightInWater`). Package only.

## Context

Diving, everything was one flat colour with a hard edge: Source turns on a fog under water, one colour by distance,
and the renderer laid it over the finished picture. Buildings behind the surface were flat silhouettes.

## Decision

1. **While the camera is in water that the renderer knows, that fog stays out.** In the water means: lower than its
   surface, and RTX Water has set the medium for the camera, so a cellar under a pool stays dry.
2. **A pass walks the part of every ray that lies in the water** and adds what the water throws towards the eye: the
   sun's light, with the shadows of everything in it and gathered into shafts by a swell, and the sky's.
3. **The light has the colour of the player's own look, and its strength follows how clear that look is.** Nearly
   clear water shows none of it from above and a clear blue around a diver; a green lake glows green. `scattering`
   says how cloudy the water is, `lightInWater` (0 to 2) scales the whole, and at 0 the water is clear.
4. **Only the sun and the Enhanced sky light the water.** Without either it stays clear and the engine's fog stays, or
   a dive on a dark night would be black.

## Consequences

- It needs `SetCameraMediumMaterial` while the eye is under water, which RTX Water calls already
  ([0440](0440-rtx-waters-camera-starts-in-the-water-under-the-surface.md)).
- Maps without water of ours keep the engine's fog. Rooms behind a window keep their daylight: a sheet of glass was
  taken for water once (runtime patch 0181).
- Two kinds of still water on one map share the colour of the one updated last; RTX Water uses one look a map.

## Alternatives considered

- **The colour of clean sea water for every look**: it turned a clear lake turquoise. The look belongs to the player.
- **Shafts seen from above**: they were spots.
