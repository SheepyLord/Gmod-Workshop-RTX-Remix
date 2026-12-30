# optics_shapes.lua

The bodies of the tool "Glass & Optics" as plain numbers. Pure Lua: server, client and [tests](../../../../tools/tests/nlglass_optics_harness.lua.md) get the same ones.

`O.Shapes` names them with their sizes (default, least, most, step), the words of the page and what one sees of a size: prism, lenses (bulging, hollow, one side flat), ball,
block, pyramid, cone, cylinder, a round brilliant and a magnifying glass. A lens is told by its curvature in percent of half a ball, so a larger one keeps its form.

| Function | What it gives |
|---|---|
| `O.Clean(id, sizes)` | sizes from outside, rounded to a quarter of a unit (degrees and percent to whole ones) and within the limits; nil for nonsense |
| `O.Build(id, sizes, detail)` | a list of `{kind, numbers, count}`, eight numbers a corner (place, normal, u, v) as in `shape.lua`. `kind`: `glass`, or `brass` and `grip` for what holds the lens of the magnifying glass. `detail` below 1: coarse, for weighing and for the preview while a slider moves |
| `O.Physics(id, sizes)` | convex parts, each a flat list of places. A hollow lens is a plate and two rings of blocks |
| `O.Measure(id, sizes)` | volume, outside and the volume of what holds it, for the weight |
| `O.Lens`, `O.Focus`, `O.Turned` | a lens' radii and thickness; how far behind it light meets and its focal length (thick lens); by how much a prism turns light |
| `O.Poses`, `O.Place` | how a body may stand, and where it goes when somebody puts it on a surface |

**What the renderer needs of them** (the test checks it for every size): closed, corners clockwise from outside, flat faces with flat normals, round ones with the true
surface's normals at each corner. Meshes are fine because a coarse one shows its facets in the light it throws: 96 round a lens or a ball with 24 rings a face, 128 round a
cone or a cylinder. A cone is 21 rings, each four fifths as wide as the one below: in one long triangle the normals of its edges run together towards the tip, and its
light would have as many stripes as it has triangles. Bodies with flat faces come from `O.Solid(planes)`, which leaves what lies behind all of them.
