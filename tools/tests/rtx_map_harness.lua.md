# rtx_map_harness.lua

Runs the RTX fixes' map interface, `packages/fixes/.../remixlua/rtx_map.lua`
([ADR 0390](../../docs/decisions/0390-the-rtx-fixes-own-map-interface.md)), in plain LuaJIT, with stand-ins for GMod's
value types and functions, for the fixes' native reader (`RTXMapReader`) and for a NikNaks map that has only NikNaks'
public methods. The two stand-ins describe the same small map: five entities, a sky camera, four leafs (one outside
the map), five faces (a sky face, a displacement, a brush entity's translucent face, a nodraw face), two static props
(one whose model file cannot be read), world lights, a displacement of power 2.

It checks, for each source:

- entities by exact class, their values as text, `origin` and `angles` parsed, 0 when missing; a new list each call;
- the sky camera and the 3D sky box, the map's bounds (with the reader, the bounds leave the sky box out);
- material names in lower case, static prop models, static props (scaled boxes, ±16 for an unreadable model) and
  props near a point;
- the LDR and HDR world lights;
- contents, clusters, leaf numbers, the clusters seen from a cluster (one shared set per cluster, nothing from outside
  the map), the clusters in a box, boxes outside the map;
- surfaces once each from the leafs inside the map with their flags, corners and triangles as new tables, texture
  coordinates, a displacement's triangles, vertices and alphas;

and then: that the lists of faces, leafs and displacements go when nobody asks for them, that leaf questions need none of
them, that a kept surface still answers and that a list asked for again is the same; that a face the reader gives no corners
(its edges name no vertex, [ADR 0512](../../docs/decisions/0512-an-edge-no-face-uses-does-not-cost-the-map.md)) is an empty
surface and no error; a model's materials (from the reader
and, as names, from NikNaks), that the map is read once and never by
the NikNaks source, that NikNaks itself is left as it is, how the source is chosen (the test override, the
`rtx_map_source` setting, a NikNaks map without one of the methods the interface calls, which the console names),
that without either source every answer is empty, and that the interface never sets a `NikNaks` global.

Usage: `luajit tools/tests/rtx_map_harness.lua <repo>`. Prints `FAIL ...` for each failed check and
`PASS rtx map (<n> checks)` at the end. Exit code 0 when every check passes, 1 otherwise. Reads the repository only.
Run by [`test_rtx_map.py`](test_rtx_map.py.md).
