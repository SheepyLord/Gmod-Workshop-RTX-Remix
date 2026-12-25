# 0580. A look under water that meets nothing sees water, and the mirror over a diver has its haze

- **Status** Accepted 2026-12-25, in the round "alive".
- **Scope** runtime patches 0201 to 0203 (the look into the water, the foam) and RTX Water's native core
  (`wavemesh.cpp`, the fine band, `runoff.cpp`). Package only. Extends
  [0556](0556-the-waters-own-light-replaces-the-engines-fog.md), [0570](0570-white-water-is-a-film-and-a-cloud.md) and
  [0571](0571-smoke-and-spray-are-sprites.md).

## Context

- For a diver the mirror on the underside of the surface was black or too clear: it had what the water takes of the
  light and not what it gives, while the direct view had both.
- A lake whose bed has a gap showed a hole there: the look leaves the basin, meets nothing, and nothing, endlessly far
  under water, came back black, or as the pure blue of the sky.
- As a lake rose to the player's eyes a deep blue patch with a hard edge opened beside them for a third of a second.
  Players choose a low refractive index because it bends the picture less; through the flank between a deep trough and
  the next crest a look then goes nearly level, to the dark far end of the lake.
- A swimmer left a perfectly regular net of light on a pool's floor: the filter of the 2-unit cells answered nothing
  where neighbours go up and down in turn both ways, and the pattern stood for half a minute.

## Decision

1. **The mirror under the surface has the haze of the depths behind it**, by the law of the direct view: in one piece,
   without shafts, less where clouds or a roof stand over it.
2. **A look from above that meets nothing looks again**, more steeply, up to four times, and finds the bed before the
   gap. What meets something is untouched.
3. **Where there is no ground at all, there is deep water**: a little of the daylight that falls into it comes back,
   in the water's own colour. A diver sees water there, too, with the sun in it.
4. **Near an eye that is level with the water troughs are limited like crests**, and so are the short waves that stand
   on the others: no patch opens beside the eyes any more.
5. **The pattern of single cells dies within a second.** Waves of 5 units and more are as they were.
6. **A splash opens sooner**, by torchlight, too: the middles of the foam's cells stay open up to more foam, and the
   cloud of air under it is a third thinner.

## Consequences

- Where a map has a gap in a lake's bed, the ground before it repeats behind it.
- **A known limit:** in water with a low refractive index a wave far away can show a black hill for a moment after a
  big fall. There the look meets something, the dark far end of the lake. A cure that keeps such looks from going
  flatter than 20 degrees is written and waits: it was tried on the bench only.

## Alternatives considered

- **The water's colour alone for a look that meets nothing**: a patch of another colour with the same hard edge.
