# rtx_map.lua

The RTX fixes' map interface ([ADR 0390](../../../../../../../../docs/decisions/0390-the-rtx-fixes-own-map-interface.md)):
what the fixes' Lua asks of the current map, answered as plain tables of this file's own making. Client realm only;
the global table `RTXMap`.

Two sources give the same answers:

- **NikNaks**, a library by Nak2 (Steam Workshop item 2861839844), when it is loaded: a subscription in a game the
  player hosts, or a server that sends it. Only NikNaks' public methods are called, and they are checked by name
  (`NIKNAKS_METHODS`), never by NikNaks' version, which changes from release to release.
- **The fixes' own reader** otherwise: the fixes' binary module reads Valve's map format itself (`RTXMapReader`,
  [ADR 0388](../../../../../../../../docs/decisions/0388-the-rtx-fixes-read-the-map-without-niknaks.md)).

Nothing in this file stands in for NikNaks: it sets no `NikNaks` global, and its names and shapes are its own.

## Starting

`autorun/cl_rtx.lua` tries `require("niknaks")` in a protected call, includes this file and calls
`RTXMap.Start()` once per map (each map starts a new Lua state). `Start` picks NikNaks when `NikNaks.CurrentMap` has
every method this file calls, the reader otherwise, and nothing when neither can read the map. It returns the
source's name; `RTXMap.Source()` gives it later (`"niknaks"`, `"reader"` or nil), `RTXMap.Ready()` whether there is
one. The archived client setting `rtx_map_source` (`auto`, default, or `reader`) makes the reader the source even
with NikNaks loaded, for tests; `RTXMap.Start(name, "reader")` does the same once. A line in the console names the
reader when it is used for a reason other than NikNaks' absence.

## The answers

Lists come back in a new table each call unless the entry says "shared": a caller may sort or add to its own list,
never change a shared record.

| Call | Answer |
|---|---|
| `Entities(class)` | The entities whose `classname` equals `class` (every entity when nil), in map order. Each entity's keys as text (the first value of a key that repeats), `origin` a Vector and `angles` an Angle (0 when the map gives none). Shared records |
| `Sky()` | The 3D sky box, `{ origin, scale, mins, maxs }`: the sky camera's position and scale, the box of the leafs of its area that its cluster sees. nil without one |
| `Bounds()` | `mins, maxs` of the map's own geometry: worldspawn's `world_mins` and `world_maxs`, or the box of the world's faces that are not sky, the 3D sky box left out |
| `MaterialNames()` | The map's material names in lower case |
| `StaticPropModels()` | The models of the static props |
| `StaticProps()` | Shared records `{ index, model, origin, angles, skin, solid, flags, scale, color, lighting_origin, fade_min, fade_max, mins, maxs }`; `mins`/`maxs` the model's box in its own space, scaled (±16 when the model cannot be read), read from the model only when first asked for |
| `StaticPropsNear(pos, radius)` | The props whose origin lies within `radius` |
| `WorldLights()` | Shared records of the lights the map was compiled with, the HDR set when HDR is on and the map has one: `origin`, `intensity` (a Vector), `normal`, `cluster`, `type`, `style`, `stopdot`, `stopdot2`, `exponent`, `radius`, `constant_attn`, `linear_attn`, `quadratic_attn`, `flags`, `texinfo`, `owner`, as Valve's map format names them |
| `Contents(pos)` | The `CONTENTS_` flags of the leaf a position is in (a detail brush, which splits no leaf, does not count) |
| `Cluster(pos)` | The visibility cluster, -1 outside the map |
| `Leaf(pos)` | The leaf's number, to tell when a position moves into another leaf. From the reader a position on a split plane goes to the front, as the engine's own lookup does; NikNaks decides such ties its own way |
| `Visible(pos)` | `{ [cluster] = true }` for the clusters seen from the position's cluster, its own included; nil outside. One shared table per cluster while it is kept (the last 128 clusters asked about) |
| `ClustersInBox(mins, maxs)` | `{ [cluster] = true }` for the leafs a box touches |
| `IsBoxOutside(mins, maxs)` | True when the box reaches into solid space outside every cluster |
| `Surfaces()` | Shared records of the faces of the leafs inside the map, displacements included, each once: `{ index, material, displacement, world, model, drawn, translucent, normal }`; `material` is the map's name for it, `world` false for a brush entity's face, `model` the number of the brush model it belongs to (0 the world's), `drawn` false for a nodraw or skip face, `normal` the face's plane as the map stores it |
| `Corners(surface)` | The surface's corners in the world, new Vectors: a brush entity's placed by the entity that names its model (`model` "`*N`", with its `origin` and `angles`), as the engine draws it |
| `Triangles(surface)` | `{ pos, normal, u, v }` three per triangle, new tables; positions and normals in the world as for `Corners`, texture coordinates over the material's size and from the model's own space; nil when it has none |
| `Displacements()` | Shared records of every displacement: `{ index, material, power, size, vertices }`, `vertices` in the map's own order, rows of `size`, each `{ pos, normal, u, v, alpha }` (the blend the mapper painted, 0-255) |
| `ModelMaterials(model)` | The names of the materials a model draws with its first skin and default body groups |
| `Leafs()` | The reader's leafs by number (the reader source only; empty otherwise) |

**What is kept.** An answer is built when first asked for and kept for the map, except the lists of every face, leaf and
displacement (`Surfaces`, `Displacements`, `Leafs` and what the reader source makes them from): they serve whoever builds
something at that moment, and are let go of when nobody has asked for one for 30 seconds. Asked for again they are read
again, as new tables with the same contents, so a caller that compares records keeps the list itself. A record somebody
kept still answers `Corners`, `Triangles` and `vertices`. `Contents`, `Cluster` and `ClustersInBox`, which are asked all
the time, use two lists of numbers that stay.

## Tests

`tools/tests/rtx_map_harness.lua`, run by [`test_rtx_map.py`](../../../../../../../../tools/tests/test_rtx_map.py.md),
runs this file in plain LuaJIT against a stand-in reader and a stand-in NikNaks map and checks both sources' answers
and their shapes.
