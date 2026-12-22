# test_skybox_room.py

Checks that the room of a map's 3D skybox stays out of the whole-map drawing
([ADR 0457](../../docs/decisions/0457-the-3d-skyboxs-room-stays-out-of-the-whole-map-drawing.md)): the RTX fixes'
twenty-seventh native patch, [skybox-room](../../packages/fixes/licenses/oversized-skinning/skybox-room/README.md), and
the fixes' Lua that calls it.

```powershell
cd tools; python -m unittest discover -s tests -p test_skybox_room.py -v
```

- **The patch** (`PatchFiles`): it follows `lua-safety` in `tools/ci/pins.json`; its complete files are its after side by
  blob id, and with the patch taken off its before side; the recorded tree is the last patch's. The module looks for the
  engine's code before it patches any of it, takes its detour off at the module's end, and names its signatures the way
  [the signature audit](../qa/hook_signature_audit.py.md) reads them.
- **The Lua** (`FixesLua`): `autorun/cl_rtx.lua` asks for the room in the autorun itself, after the binary module and
  before anything is drawn. Its block runs with LuaJIT: the map's file is read through `file.Open`, closed whatever the
  module does, and an error or a missing file becomes one console line. The switch is on the settings page.
- **The regressions** (`Regressions`; Windows with the VS 2022 Build Tools), compiled with `cl /EHsc /std:c++17 /W4 /WX`
  on the sources as the patches leave them: `skybox_room_test` (which area is the room, over maps made in memory; damaged
  and compressed lumps; what a view leaves out; `R_CullNode` and `R_DrawLeaf` of three builds) and `skybox_room_lua_test`
  (a reader in Lua that raises errors, returns something else or calls back into the module, at each of its calls).
- With `NL_GAME_ROOT` naming an install of the game, the finder also reads its `gm_construct.bsp` and `gm_flatgrass.bsp`.

Reads only this repository (and the two maps); the C++ checks write and remove scratch folders under `out\tmp`. Exit
codes: unittest's.
