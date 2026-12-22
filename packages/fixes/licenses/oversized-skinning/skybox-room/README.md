# The 3D skybox's room stays out of the whole-map drawing

[skybox-room.patch](skybox-room.patch) is the twenty-seventh native patch to the GPL-2.0 RTX fixes. It follows
[lua-safety](../lua-safety/README.md), whose `source` tree is `55a535c4572a5e96b1a915d03b3bd1ccdf29060d`. The twenty-seven patches
produce `743f46b018f19a6b5f8b4507b789ce5f7f4ee7c2`. [CI pins](../../../../../tools/ci/pins.json) · [Licence](../COPYING) ·
[ADR 0457](../../../../../docs/decisions/0457-the-3d-skyboxs-room-stays-out-of-the-whole-map-drawing.md) ·
[Report](../../../../../docs/handover/noon-sun-report.md)

A map's 3D skybox is a miniature in a sealed room of the same map. The engine never draws that room from the map, but the
whole-map drawing these fixes set up did. On gm_construct the room stands right over the plaza: it hung in the sky, and
with the Sun more than 38 degrees high no direct sunlight reached the ground.

## What the module does

- **It finds the room** ([skybox_room.h](source/skybox_room.h)) in the map's own file: the area of each `sky_camera`, when
  no area portal leads out of that area and no player starts in it. Otherwise nothing is left out, and the console's line
  says why.
- **It leaves the room's leafs out of the view's list** ([culling_patches.cpp](source/culling_patches.cpp)), with a detour
  of the engine's `R_DrawLeaf`. That function adds a leaf's faces, its displacements and the leaf itself, by which the
  client finds the static props and entities to draw. Only maps with such a room have the detour. The engine's own list of
  the areas a view can see (`g_RenderAreaBits`) decides, so a view from inside the room draws it as before: the sky
  camera's own pass (`r_3dsky 1`), or a player who flies there.
- **`R_CullNode` would not do.** The engine asks about areas there, but under the session's `r_frustumcullworld 0` the
  engine of the default, prerelease and dev branches does not call it for the world.
- **Its Lua entry** ([skybox_room_lua.h](source/skybox_room_lua.h)), `RTX_FindSkyboxRoom(size, reader)`, reads the map
  through Lua's file functions, as `RTXMapReader.Load` does, and only the five lumps that say where a place is
  (`rtxmap::Parts::Places`). `autorun/cl_rtx.lua` calls it before the map's first frame: Remix keeps an object it has
  once seen while that is out of view.
- **The switch** is `rtx_patch_hide_skybox_room` (1), also on the fixes' settings page under Advanced: Engine Patches.

An error raised by the Lua reader ends in the protected call around it. The reading then ends as a C++ exception that
releases what was read, and the function answers `false` and the reason; nothing is left out.

## Complete files

| File | Change |
|---|---|
| [skybox_room.h](source/skybox_room.h) | New: which area is the room, which leafs a view leaves out, the engine's code of both lines |
| [skybox_room_lua.h](source/skybox_room_lua.h) | New: `RTX_FindSkyboxRoom` |
| [culling_patches.cpp](source/culling_patches.cpp) | The switch, the two signatures, the detour, the Lua function |
| [map_reader.h](source/map_reader.h), [map_reader.cpp](source/map_reader.cpp) | `Parts::Places` and the areas' portals; the readers of planes, tree and entities on their own, unchanged |
| [map_reader_lua.h](source/map_reader_lua.h), [map_reader_lua.cpp](source/map_reader_lua.cpp) | `ReadPlaces`, beside `Load` on the same reader |
| [skybox_room_test.cpp](tests/skybox_room_test.cpp) | Rooms over maps made in memory, damaged and compressed lumps, what a view leaves out, the engine's code of three builds. With paths of maps as arguments it says what it finds in them |
| [skybox_room_lua_test.cpp](tests/skybox_room_lua_test.cpp) | The Lua entry with a reader that raises, returns something else or calls back, at each of its calls: 60 answers, everything released |

## Built modules

Built with `tools/ci/build_modules.ps1 -Only fixes,fixes-classic` at the recorded settings of the
[optimised build](../optimised-build/README.md) (`Release` with the full-PDB property sheet), the twenty-seven patches
checked against `fixes.patched_tree`:

| Module | Bytes | SHA-256 |
|---|---:|---|
| gmcl_RTXFixesBinary_win64.dll | 1,978,368 | `7e926e10e98e4a9b626cde4a2a277a86f4cf1bb8ccda7438d421479411a4d436` |
| gmcl_RTXFixesBinaryMain_win64.dll | 1,969,664 | `f95eac2548b2af8edcba66db9a90ca42ee18b315337e35000ca913e08668a45e` |

After a game update, [`tools/qa/hook_signature_audit.py`](../../../../../tools/qa/hook_signature_audit.py.md) reads both
signatures (`CullNodeAreas`, `DrawLeaf`). Where one no longer fits, the room is drawn as before and the console says so.

The [offline test](../../../../../tools/tests/test_skybox_room.py.md) checks the complete files against both sides of the
patch, compiles the regressions with MSVC and runs the fixes' Lua that calls the module.
