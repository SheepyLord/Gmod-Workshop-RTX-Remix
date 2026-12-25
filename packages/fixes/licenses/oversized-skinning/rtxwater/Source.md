# RTX Water native core: R19 corresponding source (GPL-2.0)

The fixes [LICENSE](../../../LICENSE) applies. `gmcl_rtxwater_win64.dll` is native Version 4 of RTX
Water: `source/rtx_water` of the public fixes commit `b5c194ec8db59b714f01de197cbe7601949d2d0d`, placed
on the patched fixes base, with [rtxwater-lua-input.patch](rtxwater-lua-input.patch) applied after it.
The loader's `tools/ci/pins.json` lists the patch in `fixes.rtxwater_patches` and records the tree it
gives (`fixes.rtxwater_tree`: `source/rtx_water` `7e707d242c863224814a29a0d3e838cbe295d579`). It sits in
this folder so the package's native source bundle (`remixbinary/src/hw`) carries it.

**What it changes** (R19, the loader's
[ADR 0112](../../../../../docs/decisions/0112-fixes-lua-apis-stay-in-the-game-and-follow-the-player.md)).
Any server's client Lua reaches `RTXWaterNative`.

- `SetSurface` skipped only polygons shorter than six floats and read coordinates in pairs, so a
  seven-float polygon read an eighth past its array (the pre-release review's F-01). A polygon is now an
  even count of at least six finite numbers.
- `SetMaterial` joined its texture paths to the game folder as they were, so `..` left it. A path with a
  root, a drive, `:`, `..`, a shortened or device segment keeps the current material.

The copies under `source/rtx_water/` are the files the patch changes, as the working tree of
`b5c194e` with it applied (CRLF): `lua_input.h` (both checks, standard C++ only), `rtxwater.cpp`,
`README.md` and `test/lua_input_test.cpp`.

**Rebuild:** the loader's `tools\ci\build_modules.ps1 -Only rtxwater` restores `source/rtx_water` from
`b5c194e`, applies the patch to the index, checks the recorded tree, then runs premake and MSBuild
Release/x64. Built 2026-11-05 on this machine: 281,088 bytes, SHA-256
`970f9dbdcb670a984cd64c798c2d31e9577af10f02502a289337684425afe5a9`.

**Tests:** `test/lua_input_test.cpp` (standard C++; the loader's `tools/tests/test_fixes_native_inputs.py`
compiles and runs it from this copy).

Both engine-line builds use this Version 4 input and its Lua input checks. The [engine-line patch](engine-lines/README.md) records the shared open check and the additional queue layout.

**Fine detail** (GitHub issue 32, the loader's
[ADR 0374](../../../../../docs/decisions/0374-rtx-water-high-by-default-and-an-ultra-quality.md)):
[rtxwater-fine-detail.patch](rtxwater-fine-detail.patch) applies after the engine-line patch and is the third entry
of `fixes.rtxwater_patches` (`source/rtx_water` `e727d3727f00ad8496f48f20529b28c6d50a95c8`). `Sim::sampleNodes` draws
32 nodes a tile side, between the simulation's (Catmull-Rom heights from the 4x4 cells around, slopes their
derivative; a node on a cell keeps the simulation's values); `Settings::step` (default 1/60, kept within
1/240-1/30) is the simulation's step, set with `SetWaves{ step }`, with the per-step constants scaled so the water
behaves the same per second; `RTXWaterNative.MaxDetail = 32` says the module can do both. Built 2026-12-07 with
`build_modules.ps1 -Only rtxwater,rtxwater-classic`: `gmcl_rtxwater_win64.dll` 309,248 bytes, SHA-256
`9d22657f9ccdb42077f304dc2863403fde37b27e2d3210f66b8fbfaa52d0c8bf`; `gmcl_rtxwaterMain_win64.dll` 309,760 bytes,
SHA-256 `cff911ace651e9bed3f5baf608401dd1eb920b07d2a8d43bbeeb819d18f1edb1`. The patch's `test/wavetest.cpp check`
compares 32 and 16 nodes, the overshoot of a ring and a splash at 1/60, 1/120 and 1/240 s.

**A whole sea** (Workshop 3855408641, gm_thermae, the loader's
[ADR 0396](../../../../../docs/decisions/0396-rtx-water-takes-a-maps-whole-sea.md)):
[rtxwater-large-water.patch](rtxwater-large-water.patch) applies after the fine-detail patch and is the fourth entry
of `fixes.rtxwater_patches` (`source/rtx_water` `35dc04218c9cbf2d133decc4f039b4ad6c52095c`). A tile wholly inside one
face (its corners) is neither clipped nor masked and shares the simulation's one all-water mask; a tile's walls are
worked out when it starts to be simulated and dropped when it settles, a full tile among full tiles has none; a
block's full tiles are drawn merged into rectangles; `SetSurface` takes up to 1,048,576 tiles
(`RTXWaterNative.MaxTiles`), and its clip, mask and output budgets count the water's edges only
(`surface_limits.h`). Built 2026-12-13 with `build_modules.ps1 -Only rtxwater,rtxwater-classic`:
`gmcl_rtxwater_win64.dll` 312,832 bytes, SHA-256
`c41bb99aedb594929ab80f01149f0fcf90476a3db96c48ff31521c3380dba9ed`; `gmcl_rtxwaterMain_win64.dll` 313,344 bytes,
SHA-256 `0a46f0a678a933f13e3e03ef9cb6fdbf7c94bd9b30401bb4aeb573009471ac50`. The patch's `test/wavetest.cpp check` adds
a full tile against a masked one beside a wall and a pillar (bit-identical) and a 600 x 600-tile sea (set up in
113 ms and 65.8 MB on this machine).

**Under water** (GitHub issue 46, the loader's
[ADR 0440](../../../../../docs/decisions/0440-rtx-waters-camera-starts-in-the-water-under-the-surface.md)):
[rtxwater-camera-medium.patch](rtxwater-camera-medium.patch) applies after the large-water patch and is the fifth entry
of `fixes.rtxwater_patches` (`source/rtx_water` `1c10a376073765d5bc1f5594bbaff7b1d81ba752`). It carries the fixes fork's
Version 5 (`a7a2de7`, its one change from Version 4) onto the package's patched Version 4: `SetCameraInWater(inWater)`,
which the packaged Lua calls once per drawn frame before `Flush`, makes the water material the camera's medium while
the view is in the water (`SetCameraMediumMaterial`, sent on the render thread with the material's jobs, again every
frame) and clears it when the view leaves the water and before the material is destroyed; `Stats().cameraInWater`;
`RTXWaterNative.Version` 5. Built 2026-12-20 with `build_modules.ps1 -Only rtxwater,rtxwater-classic`:
`gmcl_rtxwater_win64.dll` 314,368 bytes, SHA-256 `c20c38ab4042b2d0a8ea426b2ae6968c98712b471c25bfff3fe46287d87b54b7`; `gmcl_rtxwaterMain_win64.dll` 314,368
bytes, SHA-256 `f7ffe618923ba01a248d37a4082165a300202e9fc410b7bd5f81015ee55e2daa`.

**Alive water** (the loader's ADR 0543): [rtxwater-alive.patch](rtxwater-alive.patch) applies after the camera-medium patch and is the sixth entry of
`fixes.rtxwater_patches` (`source/rtx_water` `adb578f45cf597f9964fca5930f98d06632b6773`). Module Version 6: the same
wave model stepped in one pass over the tiles that move (AVX2 and FMA code chosen when the module loads, the plain loops
kept), bodies and tiles at rest that are not stepped, detail shared out so that no tile with waves is left out, waves of
2-unit cells near the eye, water thrown by every limb, white water and strings that run off bodies, water levels for
floating things, what the renderer is told of the water and of wet things, and a render queue that is walked whole only
until it is proven. What each file does: [alive/source/rtx_water/README.md](alive/source/rtx_water/README.md); whole
copies of the files the patch makes or changes lie beside it. `rtx_water_api.h` and `rtx_wet_api.h` are the renderer's
headers (MIT). Built 2026-12-24 with `build_modules.ps1 -Only rtxwater,rtxwater-classic`:
`gmcl_rtxwater_win64.dll` 663,552 bytes, SHA-256 `350c915c62758c0d10bc409d873fdf6ea636b9703e0684ff3ca4b243373f8d18`;
`gmcl_rtxwaterMain_win64.dll` 663,552 bytes, SHA-256
`a4294c60b136b620c724a415a6937088e7df04447b0d380e1aa676b208422cc1`. `test/coretest.cpp` and `test/cardtest.cpp` check the core without the
game (`tools/tests/test_rtx_water_alive.py` runs them).
