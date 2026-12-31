# test_runtime_packed_shaders.py

Runtime patch 0264 ([ADR 0750](../../docs/decisions/0750-the-package-carries-its-shaders-and-textures-packed.md)): the shaders stand
packed in `d3d9.dll`. The test takes the files from the patches and compiles them with MSVC against `third_party/zstd`
([`packed_unit.py`](packed_unit.py.md)); it is skipped where MSVC is missing. No checkout of the renderer and no shader is needed.

```powershell
python tools/tests/test_runtime_packed_shaders.py
```

- `test_the_forks_own_test`: the renderer's `test_spirv_packed.cpp`. Any words come back, damaged ones are refused, nothing is written
  outside.
- `test_the_packer`: `spirv-pack pack` writes a shader under the SHA-256 of its contents; `spirv-pack check` finds each packed shader in a
  larger file, lists it, and fails after one changed bit, for a file without shaders and for a missing one.
- `test_the_build_uses_it`: the header's writer compares the packer's digest with its own, and a newer packer writes every header again.

Exit 0: all passed. Writes only under `out\tmp` and removes it.
