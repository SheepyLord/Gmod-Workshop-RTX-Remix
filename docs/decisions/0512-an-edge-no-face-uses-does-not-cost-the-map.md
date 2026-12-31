# 0512. An edge no face uses does not cost the map

- **Status** Proposed. The user asked for a quick fix on 2026-12-23, after the update of a map's remaster had met this. It was
  finished that day, then lay on a local branch; brought onto `main`'s series of patches on 2026-12-31.
- **Scope** Package only: the RTX fixes' client module (its thirty-fourth native patch,
  [leftover-edges](../../packages/fixes/licenses/oversized-skinning/leftover-edges/README.md), both builds). No loader,
  runtime, companion or Lua change.
- **Amends** [ADR 0388](0388-the-rtx-fixes-read-the-map-without-niknaks.md) in one point: "every count, offset and index
  checked" while the map is read. Edges are now checked where a face uses them.

## Context

- Where NikNaks is not loaded, the RTX fixes read the map themselves: for a player who does not subscribe to it, and on a
  server that does not send it. When their reader refuses a map, everything that asks the map is off until the next one. Most
  of all the map's own lamps: by default the package turns them into RTX lights (Light2RTX), and found none. The light
  updater, the material categories, displacements, static props and the spawn markers ask it too.
- The reader checked both vertexes of every edge while it read the file. gm_brmovie_complete (Workshop 3761466972) has
  107,777 edges, and thirteen of them name the vertex 65535, which the map does not have. Twelve surfedges name such an
  edge. No face uses any of them.
- It is not one map. Of the 585 map files on the maintainer's disk the reader refused six more for it: gm_br_pitfalls,
  gm_gmall_2 (Garry's Mall 2) and two Site 19 maps, both of which are there twice. All were made with VBSP++; the lump of the
  original faces is empty in them, and edge 0 names no vertex. Eight other maps of that compiler, two of them of the same
  build of it, have neither, and Valve's compilers leave edge 0 as 0, 0. So it goes with some setting of VBSP++, and more
  such maps are to be expected.

## Decision

1. **The reader keeps edges and surfedges as the file has them.** Neither list costs the map any more.
2. **They are checked where a face uses them**, in `Map::faceVertices`, the only place that turns a face's side into a point:
   the side must name an edge of the map, and both ends of the edge a vertex.
3. **A face with a side that fails has no corners**, and every answer treats it as such a face. The rest of the map answers
   as before.
4. **The other checks stay.** [RESEARCH.md](../RESEARCH.md#what-the-rtx-fixes-map-reader-refuses-and-which-real-maps-that-hits)
   lists them, with what each did to the 585 files.

## Alternatives

- **To refuse the map only when a face uses such an edge.** The check of each face is needed for that too, and then one face
  would again cost the whole map.
- **To check only the end that a side starts at**, the one whose place is read. Whether a face is whole would then depend on
  the direction its sides are walked in.
- **To take 65535 as "no vertex"** and refuse any other. A compiler is free to leave another number.
- **To check a lump's place in the file only when it is read.** Tried and taken out again. One map is refused because of
  rubbish in the entries of lumps the reader never reads (ep1_citadel_00_demo of Half-Life 2: Episode One), and it is damaged
  further on as well. Nothing was gained.

## Consequences

- On gm_brmovie_complete, in the public build without NikNaks, the package makes 3,308 lights of the map's lamps where it
  made none, and runs its categories over the map. Players with NikNaks have had that all along: NikNaks keeps such an edge
  without its vertexes and never refuses the map for it. In the map's store the picture hardly changes: the ceiling is 12 %
  brighter and the rest within 5 %, because the strips on the ceiling glow by themselves.
- The seven files are read. The 518 that were read before give the same answers: all faces' corners, displacements, lights,
  static props, entities and leafs of each, compared as one digest per map.
- `edges` and `surfedges` of the reader's map are no longer safe to use as indexes.
  [`test_leftover_edges.py`](../../tools/tests/test_leftover_edges.py.md) fails when another place starts to.
- A damaged map can now be read where it was refused before, with faces missing. The game itself has to open the map first.
- **Not remedied here:** 59 of the 62 maps of Left 4 Dead 2 are refused because their light records are 100 bytes long and
  the reader knows 84 and 88, and two more are read with wrong lights. That is a change of its own.
