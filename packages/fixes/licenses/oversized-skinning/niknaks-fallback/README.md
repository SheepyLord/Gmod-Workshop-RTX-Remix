# The map reader that stands in for NikNaks

[niknaks-fallback.patch](niknaks-fallback.patch) is the twenty-third native patch to the GPL-2.0 RTX fixes. It
follows [render-thread-vars](../render-thread-vars/README.md), whose `source` tree is
`36a904743cf8db2cce1a886c0a9a4c1060afdf2d`. The twenty-three patches produce
`a882f07bcd48e1e3097aba5fb27f45ca2ffeb094`. [CI pins](../../../../../tools/ci/pins.json) · [Licence](../COPYING) ·
[ADR 0388](../../../../../docs/decisions/0388-the-rtx-fixes-read-the-map-without-niknaks.md)

The fixes' Lua reads the map with NikNaks, a Lua library by Nak2 (Steam Workshop item 2861839844) that the package
carries. Where NikNaks does not load (it is not installed, a server's client Lua does not carry it, a test install
without the Workshop), `cl_rtx.lua` stopped at its `require("niknaks")` and none of the fixes' client Lua ran. This
patch gives the binary module a reader of Source maps, the global table `RTXMapReader`. Until ADR 0390 the package's
`remixlua/niknaks_fallback.lua` put in NikNaks' place what the fixes used of it, read through that table; since ADR
0390 the fixes' own map interface,
[`remixlua/rtx_map.lua`](../../../garrysmod/garrysmod/addons/remixbinary/lua/remixlua/rtx_map.lua.md), reads through it
when NikNaks is not loaded, and through NikNaks' public methods when it is.

The reader is written from Valve's published map format (the records the Source SDK's `public/bspfile.h` and
`gamebspfile.h` describe), not from NikNaks' code. It reads VBSP versions 19 to 21 through a Lua callback (GMod's own
file system: maps in add-ons, VPKs and the Workshop are found as the game finds them), the lumps it needs only, LZMA
lumps through the SDK's tier1 decoder, at most 256 MiB of lumps, and checks every count, offset and index against the
bytes it has: a map it cannot trust is refused with a reason, never read out of bounds. One map is held at a time.

## What `RTXMapReader` has

| Function | Answer |
|---|---|
| `Load(size, reader)`, `Unload()`, `IsLoaded()` | Read a map through `reader(offset, length)` (a protected call: a Lua error never unwinds through C++); true, or false and the reason |
| `Header()` | Version, revision, counts, the static prop lump's version |
| `Entities()`, `Textures()`, `StaticPropModels()` | The entity lump's key/value pairs in file order; the texture name table; the static prop models |
| `Faces()`, `Face(i)`, `FaceVertices(i)`, `TexInfo(i)` | Faces with their plane, flags, texture and displacement; a face's corners; texinfo vectors and texture size |
| `Leafs()`, `LeafFaces(i)`, `LeafDisplacements()` | Leafs; a leaf's faces; for each leaf, the displacements whose base face's box touches it (the map's leaf face lists hold none) |
| `Models()`, `StaticProps()`, `WorldLights(hdr)` | Brush models; static props (versions 4 to 12, record sizes 56 to 128, Source 2013's 72-byte version 10 told apart from later games'); world lights (88-byte records, and 84 where only that size fits) |
| `DispInfos()`, `DispVerts()`, `Displacement(i)` | Displacement records and vertices; a displacement's grid (from the face corner nearest its start position, in the map's vertex order), its vertex normals (the mean of the triangles' normals) and triangles |
| `LeafAt(pos, node)`, `ContentsAt(pos)`, `LeafsInBox(mins, maxs, node)`, `BoxOutside(mins, maxs)` | Queries on the node tree: contents are the leaf's with those of its brushes that hold the point; a box that touches a node's plane counts on both sides; a box is outside when a leaf it touches is solid and in no cluster |
| `WorldFaceBounds(skipMins, skipMaxs)` | The box of the world's faces that are not sky, leaving out the faces wholly inside the given box: what vbsp writes as worldspawn's `world_mins` and `world_maxs`, for a map without them |
| `VisibleClusters(cluster, pas)`, `Clusters()` | A cluster's PVS (or PAS), decoded from the visibility lump |
| `TraceFaces(start, end)` | The first world face a segment meets, displacements by their triangles |
| `ModelBoxes(mdl)` | A compiled model's hull and view boxes, from its file's header |

## Complete files

| File | Change |
|---|---|
| [map_reader.h](source/map_reader.h), [map_reader.cpp](source/map_reader.cpp) | New: the reader, SDK-free C++17 (`rtxmap::Map::read`, the queries, `parseEntities`, `modelBoxes`) |
| [map_reader_lua.h](source/map_reader_lua.h), [map_reader_lua.cpp](source/map_reader_lua.cpp) | New: the `RTXMapReader` table; the reader callback through `PCall`; LZMA through `CLZMA` |
| [module.cpp](source/module.cpp) | `GMOD_MODULE_OPEN` registers `RTXMapReader` after the startup asset bindings |
| [map_reader_test.cpp](tests/map_reader_test.cpp) | A map built in memory and read back: structure, texinfo names, leaf areas and flags, edge signs, the node walk, contents with a brush, boxes (touching a plane, outside the map), PVS and PAS decoding, a displacement's grid, normals and triangles, its leafs, the world's faces' box, 84- and 88-byte world lights, entities with repeated keys and unquoted text, static props of versions 4, 5, 6, 10 and 11; refused input: a bad ident, an unknown version, a short header, a lump past the file, a bad node child, a face's edge range, static prop records that do not fill their lump, a compressed lump without a decoder |

## Built modules

Built with `tools/ci/build_modules.ps1 -Only fixes,fixes-classic` at the recorded settings of the
[optimised build](../optimised-build/README.md) (`Release` with the full-PDB property sheet), the twenty-three patches
checked against `fixes.patched_tree`:

| Module | Bytes | SHA-256 |
|---|---:|---|
| gmcl_RTXFixesBinary_win64.dll | 1,945,088 | `9e027071a156c3be816000fe92973987bb2caaaaccf044e23f21120f179a0980` |
| gmcl_RTXFixesBinaryMain_win64.dll | 1,936,896 | `db34b9eda8352b21842d859a911d5fbc4b6f5e089051d07dc59f40d93f0ca2f9` |

The [offline test](../../../../../tools/tests/test_niknaks_fallback.py.md) checks the complete files against both
sides of the patch, that the module registers the table and reads only through its callback, and compiles the
regression with MSVC; [`test_rtx_map.py`](../../../../../tools/tests/test_rtx_map.py.md) runs the map interface over a
stand-in reader.
