# geometry.lua

A pane's frame and outline, in both realms. `ValidDefinition` refuses anything not finite, bounded and convex and snaps the
rest to the grid of the wire. `FromEntity(ent, physicsOnly)` reads the largest brush face (or a prop's convex shape) and
returns the frame, the outline round its own middle and the thickness: a window counts as one unit at most, whatever its
brush measures; `frame.depth` keeps where the brush's faces lie. `Glass(material)` says which of our glasses comes nearest
to a map's by its name. `Convexes` makes the collision; what one sees is made by
[`shape.lua`](shape.lua.md).
`WorldPoint`, `LocalPoint`, `WorldVector`, `LocalVector` go between a frame and the world. Creates nothing in the game.
