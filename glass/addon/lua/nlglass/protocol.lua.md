# protocol.lua

What a pane and a hit look like on the wire, in both realms.

- `WriteRecord` / `ReadRecord`: a pane's definition (outline, thickness, strength, kind, shard size), frame, damage, up to
  eight impacts, its cells and the groups they came from, with shared corners. About 10 KiB when a pane is full of cracks.
- `WriteImpact` / `ReadImpact`: place, direction, energy, seed, kind, speed (0 to 1,023) and up to eight discs of what came
  through (x, y, radius). 24 bytes, up to 80.

Coordinates are 1/1024 of a unit, so that server and clients cut the same glass. Counts are bounded by their bits. Only the
server writes records. No pose of a broken piece is ever sent.
