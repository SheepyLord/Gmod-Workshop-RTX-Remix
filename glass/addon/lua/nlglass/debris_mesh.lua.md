# debris_mesh.lua

Geometry of broken pieces, included by [`debris.lua`](debris.lua.md); plain numbers, no entity.

- `Geometry(poly, thickness, color, field, fine, craze)` checks a convex counter-clockwise polygon (finite, bounded, not
  degenerate; `nil` otherwise) and returns the hull for the physics, centre, radius, mass and area, and two surfaces: faces
  and sides are one closed body of glass, whose sides the renderer draws as threads of light and knows by their leaning
  normals; the flakes along the edge have a material of their own. The outline is bent by the pane's field
  ([`shape.lua`](shape.lua.md)); `fine` false bends the corners only.
- A **chip** below two square units is one of twelve shapes that all chips share, drawn to its size: one draw, no upload.
- A **clump** of tempered glass (`craze`) is one surface, the white web, hundreds of dice that still hold together.
- `Group(fragments, color)`: up to eight far fragments as one rigid body, each with its own shape.
- `Build(geometry)`: its meshes: from the moment it leaves its frame a shard is one thin sheet of glass with its walls as an edge, in the air as in a pile, so that nothing
  changes when it comes to rest, and shards that touch are clear (closed bodies held on to a ray, and piles were black). `Transformed(piece, glass, n, rim, m)` appends a settled piece in world space with one
  basis for all its vertices. `Place(piece, scale)` pushes its matrix, written only after a new pose or scale.

No files, hooks or messages. A refused upload raises, with nothing left behind.
