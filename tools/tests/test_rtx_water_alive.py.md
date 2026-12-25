# test_rtx_water_alive.py

RTX Water's native core as module Version 6 (ADR 0543): `rtxwater-alive.patch`, the sixth patch on the water's source.

```powershell
python -I -m unittest discover -s tools\tests -p "test_rtx_water_alive.py"
```

- `AliveWaterRecordTests`: the patch is the last of `tools/ci/pins.json`'s and both module builds in
  `rtxwater/engine-lines/builds.json` name it and the pinned tree; the copies under `rtxwater/alive/source/rtx_water`
  are byte for byte what the patch makes; the renderer's two headers the core carries (`rtx_water_api.h`,
  `rtx_wet_api.h`) are the ones the runtime patches make (where one adds them, with what later ones change); a renderer
  of the wet interface's first version is still told of wet things, only without zones; an add-on older than Version 6
  gets no flying water of the core's.
- `AliveWaterCoreTests` (skipped without MSVC) compiles those copies with the module's switches and runs `coretest`
  (vector code against plain loops, bodies and tiles at rest, the water under a crate, the borders between details, the
  fine band against exact deep water, what bodies throw: crowns, jets, drops, budgets, closed meshes; what is no hit; the
  foam a fall, a wake and a blast leave, and that none is worked out when it is off; eddies, the render queue's ends) and
  `cardtest` (white water, breaths under water and strings that run off a body: budgets, bounds, closed meshes).

**Inputs:** the patch, its copies, the pins, the build record, `runtime/patches`. **Writes:** a scratch folder in
`out\tmp`, removed again. **Exit:** unittest's.
