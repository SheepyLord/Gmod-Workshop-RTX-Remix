# niknaks_fallback_harness.lua

Runs the package's `remixlua/niknaks_fallback.lua` ([ADR 0388](../../docs/decisions/0388-the-rtx-fixes-read-the-map-without-niknaks.md))
in plain LuaJIT with stand-ins for GMod's `Vector`, `Angle`, `Color`, `Material`, `file` and `bit`, and a stand-in
`RTXMapReader` holding a small made-up map, then checks what the fixes' Lua relies on:

- a loaded NikNaks is never replaced; the fallback installs in its place otherwise and reads the map at the first
  question, once;
- `FindByClass` finds the class names that contain the name, in map order, as a new list of the same entity tables;
  text stays text (the first of a repeated key), a number becomes one, `origin` is a Vector and `angles` an Angle, every
  entity has both (0 when missing or not three numbers); `GetEntities` is keyed from 0;
- the sky camera's position and scale, and the sky box from the leafs of its area in the clusters its cluster sees;
- `GetTextures` (in lower case) and `GetStaticPropModels` return new lists;
- faces by index with their brush model, `ShouldRender` (only nodraw faces are not), `IsTranslucent`, materials looked
  up once per name, a fan of triangles with texture coordinates over the texture's size and their own vectors, a
  displacement's grid with its vertex normals, info and vertices from 0, its triangles;
- leafs: outside when solid and in no cluster, their displacements only when asked, the same face objects;
- `PointInLeafCache` reports a change only when the leaf changes; clusters, the PVS as a cached set (empty outside the
  map), the PAS, contents, boxes outside the map, `AABBInLeafs`;
- a trace that meets a displacement gives its face; one that meets nothing is still a table;
- no `GetModels` or `GetModel` (NikNaks 0.73 has neither); the world's bounds from worldspawn's `world_mins` and
  `world_maxs`, else the reader's box of the world's faces leaving out the 3D sky box; world lights from 0 (LDR and HDR);
- static props from 0 with NikNaks' field names (`PropType`, `Origin`, `Angles`, `Skin`, `First_leaf`, `LeafCount`,
  `version`), no colour before version 7, model bounds from the model's header scaled by the prop's scale and a default
  box when the file cannot be read, props found by origin;
- `ModelMaterials`: the material of each mesh `util.GetModelMeshes` gives for the first skin and default body groups,
  each once; none for a model without meshes;
- a map that cannot be opened answers with empty tables and never an error.

Usage: `luajit tools/tests/niknaks_fallback_harness.lua <repo>`; run by
[test_niknaks_fallback.py](test_niknaks_fallback.py.md). Prints `PASS niknaks fallback` and exits 0, or prints each
failed check and exits 1. Reads the package's file only; writes nothing.
