# test_surface_pbr_v2.py

Verifies that `surface-pbr-v2.patch` is pinned in `tools/ci/pins.json`, applies cleanly onto the surface converter
files, compiles `tests/surface_pbr_v2_test.cpp` under MSVC `/W4 /WX`, and passes all Surface PBR v2 regression checks
(Silver Palace Alf, ARC9/CS:GO gunmetal, true BFT/MWB, POM height, emissive, styles, UV islands, and sub-region JSON rules).

## Usage

```powershell
python -m unittest tools/tests/test_surface_pbr_v2.py -v
```

## Inputs and Outputs

- Reads `tools/ci/pins.json`, `surface-pbr.patch`, `surface-pbr-v2.patch`, `dds_codec.h`, and optional `rtx_surface_net.dat.xz`.
- Writes temporary build/test outputs under `out/tmp/` and deletes them on exit.

## Side Effects and Exit Codes

No permanent side effects outside `out/tmp/`. Exits `0` when all tests pass, non-zero on failure.
