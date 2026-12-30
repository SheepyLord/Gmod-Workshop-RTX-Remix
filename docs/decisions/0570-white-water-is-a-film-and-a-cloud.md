# 0570. White water is a soft film and a cloud of air, and it dies like foam

- **Status** Accepted 2026-12-24, in the round "alive": the user's "I want the water form effect to be improved, the
  current one looks too messy" (foam). The look of the film (decisions 3, 5 and 6) is replaced by
  [0710](0710-foam-covers-a-share-of-the-water-and-opens-by-holes.md).
- **Scope** runtime patches 0186 to 0191, 0193 and 0194, and RTX Water's native core (`plunge.h`). Package only.
  Replaces the foam of [0557](0557-white-water-rings-and-a-wet-edge-in-the-renderer.md) (its decision 1) and changes
  its wet edge.

## Context

One fall sent 5 discs, 339 flecks from landing drops and a white first wave; the renderer drew all of it as a hard
white lace that tore into threads. Somebody who walked through knee-deep water for two seconds sent 67 discs and 4,177
flecks.

## Decision

1. **Less is sent.** A fall is one disc and one ring for the whole body, a third of the area of before; nothing for
   drops, drips, small things, walkers and swimmers.
2. **Two kinds instead of one.** Air that something took down is a cloud in the water: soft, without an edge, gone
   after about a second. On top lies a thin film of bubbles. Both are kept as amounts at the nodes of a torus round
   the camera.
3. **It dies like foam.** The film breaks up into cells of a hand's breadth. Their middles open first and the strings
   between them hold longest; a last lace fades within two seconds. The outline is uneven, another one at every place.
4. **A hole is a hole**: the cloud under the film is only about two thirds as white, or it fills every hole with white
   again.
5. **The water does not tear it.** Cells go only half the way with the water; drawn out by a splash nothing of them
   would be seen.
6. **Neither is a white surface.** The film is a white layer of the water's own material and lets the rest of the
   light through; the cloud is worked out in five steps along the camera's way. So there is no noise.
7. **White is no paint**: the light is that of smoke and steam
   ([0544](0544-see-through-particles-are-lit-from-a-grid-of-their-own.md)). In a turquoise pool it is a cool white.
8. **A shore is a little darker, and nowhere brighter than dry sand**: three quarters of its brightness instead of
   half, on half the width. Ground that a map lays as decals over an older one stays dry.
9. **Every part has its switch and its strength**, works at once and costs nothing at 0.

## Consequences

- `rtxwater_AddFoam` means more than before: a disc takes air down, a ring does not. Reflections see the mesh without
  foam.
- By torchlight the middle of a person's splash stayed closed white for about 0.3 s, until
  [0580](0580-a-look-under-water-that-meets-nothing-sees-water.md).
- Its time was not measured. With no water near the primary rays' shaders are as large as before.

## Alternatives considered

- **The old lace with fewer threads**: the flow stretches it into threads over the whole splash, and that is what
  looks messy. **Soft islands without cells**: a critic who knew nothing of the work called them a plastic bag. **A
  closed plate that fades**: at one second it looks like a jellyfish. **Foam as an opaque hit with dice for its share
  of a pixel**: noise at soft edges.
