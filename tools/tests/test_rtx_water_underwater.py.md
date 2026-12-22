# test_rtx_water_underwater.py

Tests for RTX Water's view from under the water (GitHub issue 46,
[ADR 0440](../../docs/decisions/0440-rtx-waters-camera-starts-in-the-water-under-the-surface.md)): while the view is in
the water the native core gives Remix the water material as the camera's medium.

- `UnderwaterCameraTests` (needs LuaJIT, skipped without it): runs
  [`rtx_water_underwater_harness.lua`](rtx_water_underwater_harness.lua.md) for each of its scenarios: the engine's
  answer for the view origin, slime, once a frame, the switch `rtx_water_underwater_camera`, a core without the
  function, no running core.
- `UnderwaterCameraRecordTests`: `tools/ci/pins.json` lists `rtxwater-camera-medium.patch` last and both module builds
  in `packages/fixes/licenses/oversized-skinning/rtxwater/engine-lines/builds.json` record it, the patched and shared
  trees, the headers and the project file they were built with (the fixes' own `source` tree goes into nothing of RTX
  Water and may differ) and the size and SHA-256 the fixes part indexes; the patch sends
  `SetCameraMediumMaterial` from a render-thread job queued with the material's, clears the medium before the material
  is destroyed, registers `SetCameraInWater`, reports `cameraInWater` and Version 5, and changes only the core's
  `rtxwater.cpp` and `README.md`; `cl_native.lua` tells the core from `util.PointContents(EyePos())` and the switch,
  from the draw hook that leaves out depth and sky passes.

## Usage

```
python -m unittest tools.tests.test_rtx_water_underwater
```

Reads repository files only; writes nothing. Exit code 0 when every test passes.
