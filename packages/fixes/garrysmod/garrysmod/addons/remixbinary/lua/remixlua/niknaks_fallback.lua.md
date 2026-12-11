# niknaks_fallback.lua

The RTX fixes' own map reader in NikNaks' place ([ADR 0388](../../../../../../../../docs/decisions/0388-the-rtx-fixes-read-the-map-without-niknaks.md)).

The fixes' Lua reads the map with NikNaks, a library by Nak2 (Steam Workshop item 2861839844) that the package also
carries (version 0.73). Where NikNaks does not load in the client realm (it is not installed, a server's client Lua
does not carry it, a test install without the Workshop), `cl_rtx.lua` includes this file and calls
`RTXNikNaksFallback.Install()`, which sets the global `NikNaks` to a table with what the fixes use of it: `CurrentMap`
and `ModelMaterials` (and `RTXFallback = true`, and `VERSION` and `Version` 0: NikNaks' loader compares them with its
own version before it replaces the table, so a real NikNaks loaded later takes over instead of stopping with an error;
ADR 0389). NikNaks itself is used whenever it loads; this file never replaces a
loaded NikNaks. `rtx_niknaks_fallback 1` (archived, from the next map) has `cl_rtx.lua` use this reader even when NikNaks
is installed, for tests, unless another add-on has already loaded NikNaks.

The map is read by the fixes' binary module (`gmcl_RTXFixesBinary`, its `RTXMapReader` table, the native patch
[niknaks-fallback](../../../../../../licenses/oversized-skinning/niknaks-fallback/README.md)), through GMod's own file
system (`file.Open("maps/<map>.bsp", "rb", "GAME")`), at the first question asked of `CurrentMap`, once. The file is
written from Valve's map format, the calls the fixes make and what NikNaks 0.73 was seen to answer on the same maps
(`tools/qa/niknaks_probe.lua`); it shares no code with NikNaks.

## What `CurrentMap` answers

| Call | Answer |
|---|---|
| `FindByClass(class)` | A new list (from 1) of the entities whose class name contains `class`, as NikNaks finds them ("light" also finds `light_spot`, `light_environment` and `point_spotlight`), in map order |
| `GetEntities()` | Every entity, keyed from 0 in map order. Each is a table of its keys (the first value of a key that repeats): `origin` a Vector, `angles` an Angle (both 0 when the map gives none), `rendercolor` a Color, a value that is a number a number, the text otherwise |
| `GetTextures()`, `GetStaticPropModels()` | New lists (from 1) of the map's material names in lower case and of its static prop models |
| `GetStaticProps()` | The static props, keyed from 0, with NikNaks' field names: `Index`, `version`, `PropType` (the model), `Origin`, `Angles`, `Skin`, `Solid`, `Flags`, `FadeMinDist`, `FadeMaxDist`, `LightingOrigin`, `ForcedFadeScale`, `MinDXLevel`, `MaxDXLevel`, `First_leaf`, `LeafCount`, `DiffuseModulation` (a Color, from static prop version 7); `GetPos`, `GetAngles`, `GetModel`, `GetModelBounds` (the model's hull from its file, not turned, scaled; 16 units each way when the file cannot be read) |
| `FindStaticInSphere(pos, r)` | The static props whose origin lies within `r` of `pos` |
| `GetFaces()` | The faces, keyed by index from 0: `GetIndex`, `IsDisplacement`, `GetMaterial` (the engine's material, looked up once per name), `GetTexture`, `ShouldRender` (no nodraw flag), `IsTranslucent` (the translucent flag), `GetVertexs`, `GenerateVertexTriangleData` (`{pos, normal, u, v}`, three per triangle, the normal the face's plane's; texture coordinates over the texture's size), `GenerateVertexData` (a displacement's grid in the map's vertex order with vertex normals, texture coordinates from the surface before displacement), `GetDisplacementInfo` (`power`, `DispVertStart`, ...), `__bmodel` (0 for the world, a brush entity's model otherwise) |
| `GetLeafs()` | The leafs, keyed from 0: `GetIndex`, `GetCluster`, `GetContents`, `IsOutsideMap` (solid and in no cluster), `GetFaces(includeDisplacements)` (the map's leaf faces; when asked, also the displacements whose base face's box touches the leaf, since the map's lists hold none) |
| `GetDispVerts()` | The displacement vertices, keyed from 0: `vec`, `dist`, `alpha` |
| `GetWorldLights()`, `GetWorldLightsHDR()` | The world lights, keyed from 0, with the map's field names (`origin`, `intensity`, `normal`, `type`, `style`, `cluster`, `radius`, the three attenuations, ...) |
| `HasSkyBox`, `GetSkyBoxPos`, `GetSkyBoxScale`, `GetSkyboxSize` | From the `sky_camera` entity; the size is the box of the leafs of the sky camera's area in the clusters its cluster can see |
| `GetBrushBounds()` | worldspawn's `world_mins` and `world_maxs` (vbsp's box of the map's own geometry); for a map without them the same box from the world's faces that are not sky, leaving out the 3D sky box |
| `ClusterFromPoint`, `PointContents`, `PointInLeafCache(node, pos, last)`, `AABBInLeafs(node, mins, maxs)`, `IsOutsideMap`, `IsAABBOutsideMap` | Answers from the map's node tree: the contents are the leaf's, with those of its brushes that hold the point; a box that touches a plane counts on both sides; a box is outside when a leaf it touches is solid and in no cluster |
| `PVSForOrigin(pos)`, `PASForOrigin(pos)` | The clusters seen (or heard) from the position's cluster, a table keyed by cluster number, kept per cluster; empty outside the map |
| `SurfaceTraceLine(start, end)` | Always a table: `Hit`, `HitPos`, `HitNormal`, `Fraction`, `Face`, `HitTexture`; the first world face the line meets, displacements by their surface |

`GetModels` and `GetModel` are left out: NikNaks 0.73 has neither, and the fixes check for them before they call
them, so they take the same way with this file as with that NikNaks.

`NikNaks.ModelMaterials(model)` lists the materials (engine materials) of the meshes the engine builds for the
model with its first skin and default body groups (`util.GetModelMeshes`), each once.

A map that cannot be read answers with empty tables, says so once in the console and never raises an error.

## Where it answers otherwise than NikNaks 0.73

Measured on gm_construct and gm_flatgrass ([the report](../../../../../../../../docs/handover/niknaks-fallback-report.md)):
`GetTextures` keeps the map's first material name, which NikNaks leaves out; `SurfaceTraceLine` gives the first face a
line meets, where NikNaks missed some walls, went through a floor to its underside and met no displacement; a leaf's
displacements differ in 12 of 1,916 leaf and displacement pairs on gm_construct (none on gm_flatgrass); the vertices
of `GenerateVertexTriangleData` and `GenerateVertexData` have no `tangent`, `binormal`, `u1`, `v1`, `color` or
`userdata`, which the fixes do not read.

## Tests

[`tools/tests/test_niknaks_fallback.py`](../../../../../../../../tools/tests/test_niknaks_fallback.py.md) runs this file
in plain LuaJIT against a stand-in reader and checks the native reader offline; `tools/qa/niknaks_probe.lua` compares
it with NikNaks in a game ([TESTING.md](../../../../../../../../docs/TESTING.md)).
