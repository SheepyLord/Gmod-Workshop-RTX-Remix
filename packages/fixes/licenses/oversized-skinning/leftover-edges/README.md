# An edge no face uses does not cost the map

[leftover-edges.patch](leftover-edges.patch) is the thirty-fourth native patch to the GPL-2.0 RTX fixes, for both client
modules. It follows [water-kinds](../water-kinds/README.md). The `source` tree that all of them give is in the
[CI pins](../../../../../tools/ci/pins.json). · [Licence](../COPYING) ·
[ADR 0512](../../../../../docs/decisions/0512-an-edge-no-face-uses-does-not-cost-the-map.md)

The module's map reader ([niknaks-fallback](../niknaks-fallback/README.md)) checked every edge of a map while it read the
file, and refused the whole map for one that names a vertex the map does not have. The compiler VBSP++ can leave such
edges behind, edge 0 always among them. No face uses them, and the maps are sound. Where NikNaks is not loaded, everything
the fixes ask of the map was off on them, the RTX lights made from the map's own lamps among it.

## What the reader does now

- **It keeps edges and surfedges as the file has them.** No check of theirs refuses the map any more.
- **It checks them where a face uses them**, in `Map::faceVertices`, the only place that turns a side of a face into a
  point: the side must name an edge of the map, and both ends of that edge a vertex.
- **A face with a side that fails has no corners.** Every answer treats it so: `FaceVertices` gives an empty list,
  `Displacement` nil and a reason; `TraceFaces`, `LeafDisplacements` and `WorldFaceBounds` pass it by. The rest of the map
  answers as before. No compiler writes such a face as far as we know. A map somebody has made to do harm can have one,
  and a server can send that map.

Every other check of the reader stays, and still refuses the map.

## Complete files

The files as the module is built from them, with what [surface-pbr](../surface-pbr/README.md) changed in the reader.

| File | Change |
|---|---|
| [map_reader.cpp](source/map_reader.cpp) | The two checks of the whole lists gone, the check in `faceVertices` |
| [map_reader.h](source/map_reader.h) | Says that `edges` and `surfedges` are as stored, and what `faceVertices` gives |
| [map_reader_test.cpp](tests/map_reader_test.cpp) | Edges without a vertex and surfedges without an edge that no face uses, edge 0 among them: the map answers as without them. The same under a face, each side, either end or both, just past the last vertex and at the format's limits: no corners, and a second face of the same map untouched. The refusals of damaged maps, each now for its own reason |
| [map_reader_lua_test.cpp](tests/map_reader_lua_test.cpp) | The same two maps through `RTXMapReader`, with and without a displacement on the face |

## Built modules

Built with `tools/ci/build_modules.ps1 -Only fixes,fixes-classic` at the recorded settings of the
[optimised build](../optimised-build/README.md) (`Release` with the full-PDB property sheet), the thirty-four patches
checked against `fixes.patched_tree`:

| Module | Bytes | SHA-256 |
|---|---:|---|
| gmcl_RTXFixesBinary_win64.dll | 2,310,656 | `7e3b1faca4ca822cd65b5b9f7dba1a0137023f7ec66788eaa5c658025bae19e8` |
| gmcl_RTXFixesBinaryMain_win64.dll | 2,302,464 | `68d17ff7b5bfce0507347cb84edb06223974cf9d69dc7ea980608d6e0d128383` |

The [offline test](../../../../../tools/tests/test_leftover_edges.py.md) checks the complete files against both sides of the
patch, that nothing else reads the unchecked lists, and compiles the reader's regression with MSVC;
[test_lua_safety.py](../../../../../tools/tests/test_lua_safety.py.md) runs the Lua table's.
