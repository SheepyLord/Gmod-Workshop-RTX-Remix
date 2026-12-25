# 0579. Loose glass lies on what stands there

- **Status** Accepted 2026-12-25, in the round "alive".
- **Scope** The glass add-on (`debris_*.lua`, `guests.lua`) and its native module (`bearers.cpp`, `grains.cpp`).
  Package only. Extends [0568](0568-loose-glass-gives-way.md) and takes most of its limits away.

## Context

- Dice, splinters and flakes came to rest on the map's floors only. From a table, a crate or a lift they slid off and
  were gone after a while, a table kept a clean square under it, and at the edge of a step some hung in the air.
- Two floors less than 48 units over one another shared the height of their heaps.
- Somebody who joins without the package met panes that stopped them unseen.

## Decision

1. **What stands there bears, where one sees it.** A thing that fills its box bears as that box, another by the
   triangles of its model (the boards of a lid, the curve of a roof), given to the module once a model, a snapshot
   after its collision shape; a brush by what one sees of it from above.
2. **What lies on a thing is one mesh in that thing's own frame.** It rides along with what moves slowly, slides off
   what tilts beyond thirty degrees, is left behind by a jerk, and falls when the thing is pulled away, blown up or
   removed. Under a table the floor gets what falls beside it.
3. **Stairs and walls**: every die comes to rest on a tread, and none that drifts along a wall is lost in it. Two
   floors sixteen units over one another know nothing of each other's heaps.
4. **A die that comes to rest stops turning first** and looks as it did.
5. **Guests without the package** see plates of the game's own glass over whole panes near them. Nobody else is told
   of these.

## Consequences

- In the game 3,610 of 10,890 dice lay on a table, a crate and a chair under the pane, and 10,458 of 10,458 went up
  with a lift. Of 2,000 dice on ten treads all lie now, 1,837 before (offline).
- A model of more than some two thousand triangles, or one that a script has scaled, bears by its collision shape,
  whose top is not everywhere where one sees it. Nobody's body is a floor.
- The plates stood over whole panes at a guest and nowhere at the host, and were gone 0.2 s after a break (seen in two
  games on one computer). For the first 21 s after joining a guest still runs into panes unseen.
- A prop that is part of the map, such as a car in a street, bears by its collision shape. A lift of the map's own
  brushes was tested with stand-ins only.
- What is taken away while nothing moves is noticed within a tenth of a second.
