# 0550. Broken glass has a look of its own, bent by one field

- **Status** Accepted 2026-12-24, in the round "alive". How tempered glass comes down and what lies on the floor is
  [0568](0568-loose-glass-gives-way.md)'s now.
- **Scope** The glass add-on's `shape.lua`, `look.lua`, `debris_mesh.lua`, `client.lua` and their neighbours, the
  Remix mod `nlglass_rtx` and the tag textures of the part [`glass`](../../packages/glass/README.md), `tools/glass`.
  Package only. Changes how the pieces of [0070](0070-glass-overhaul.md) look, and when a client builds the collision
  of a broken pane, which [0087](0087-glass-shards-and-environment.md) had in the frame of the break.

## Context

- Cracks were straight wires of the game's white, shards slabs of a unit thick that the renderer saw inside out and
  black, and the material came from another add-on's texture.
- The cells of the fracture have straight edges, which collision, server and messages need.
- In films of the first version the break itself could hardly be read: see-through shards with hair-thin edges before
  a dark room.

## Decision

1. **The fracture stays as it is; the client bends every edge that is a crack by one smooth field of the pane**
   (`shape.lua`), so that a rim and the shard that left it fit. Glass is drawn 7 mm thick, collision keeps one unit.
2. **Each surface has a tag texture of ours** (NOLOD,
   [0426](0426-tag-textures-keep-their-hash-at-every-texture-detail.md)) and a material in a Remix mod of the glass
   part, written with all its pictures by `tools/glass`.
3. **Glass breaks in shells.** Along every broken edge a band on one face carries flakes, cut out by the picture, up
   to three times as wide where it was struck; it is what makes a splinter visible. Flakes, crumbs and crushed glass
   are opaque or cut out and thin (light on their back comes through), so they shine against the sun.
4. **Cracks are decals** on the face somebody looks at. Tempered glass that has let go is glass with a milky layer and
   a facet for each die, pale, with darker lines between the dice. Rain is 64 pictures of slopes that the renderer
   plays.
5. **Meshes go up as plain numbers** through the mesh library, pieces as quads.
6. **The engine gets few polygons, and not twice in a frame.** Its collision of what is left takes a tenth of a
   millisecond for each convex polygon, so it gets as few as the cuts allow (`Fracture.Solids`), and the client's copy
   has a frame of its own (half a second later in single player, where nothing is predicted).

## Consequences

- No texture or material of another author is left in the add-on's look (the fixes' `mat_C0C4BC4C02DBDF70` stays for
  older servers, with the colour of window glass).
- A new surface needs a tag, a picture, a row in `materials.py` and a line in `tools/workshop.json`. Tests check that
  they belong together, that what is laid on glass stands in `rtx.decalTextures` and the dust in
  `rtx.particleTextures`, and that the package holds what the tools make.
- Views that the game rasterizes itself (cameras, monitors, scopes with a picture of their own) get the game's own
  glass.
- The side walls of panes and shards are glass too, one closed body with the faces
  ([0545](0545-closed-bodies-of-glass.md)). The renderer draws them as threads that gather sun, sky and lamps
  ([0547](0547-lamps-in-the-mirror-of-glass-and-water.md)), and tells them from the long thin triangles of a face by
  their corner normals, which lean outwards (0.35) and must never be flat. The flakes along the edge stay white and
  opaque.
