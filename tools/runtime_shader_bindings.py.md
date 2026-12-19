# runtime_shader_bindings.py

Checks a built runtime tree: every managed shader binds what its C++ pipeline layout declares
([ADR 0428](../docs/decisions/0428-shader-bindings-match-their-layout-on-amd.md), GitHub issue 45).

The runtime declares each compute and ray generation pass's descriptors in C++ (`BEGIN_PARAMETER()` ...
`END_PARAMETER()` in a `ManagedShader` class, with the binding macros of `rtx_shader_manager.h`: `TEXTURE2D`, `SAMPLER2D`,
`SAMPLER`, `RW_TEXTURE2D`, `CONSTANT_BUFFER`, ...) and builds the pipeline layout from that list; the shader's SPIR-V
declares its own bindings. Vulkan requires a shader resource's descriptor type to match the layout's
(VUID-VkComputePipelineCreateInfo-layout-07990) and every resource the shader declares to be in the layout (-07988).
NVIDIA's driver accepts a mismatch; AMD's refuses the pipeline ("DxvkComputePipeline: Failed to compile pipeline"), the
pass never runs, and on Radeon cards the RCAS pass's combined `Sampler2D` left the picture one flat colour (runtime
patch 0142).

```powershell
python -I tools\runtime_shader_bindings.py --tree <runtime source tree>
python -I tools\runtime_shader_bindings.py --tree <tree> --build _CompRelease_x64
```

[`runtime/build_runtime.ps1`](../runtime/build_runtime.ps1.md) runs it after every compile, before anything is
imported, so GitHub's package workflow runs it too.

| Input | Read from |
|---|---|
| the binding macros | `<tree>\src\dxvk\rtx_render\rtx_shader_manager.h` |
| binding numbers and binding lists | object-like `#define`s of the headers under `<tree>\src` (`.h`, `.slangh`, `.hlsli`, `.inl`), evaluated as integer expressions (`+ - * / << >> \| &`, parentheses, hex, `u`/`l` suffixes) |
| the declarations | every `class X : public ManagedShader` under `<tree>\src\dxvk` with its `SHADER_SOURCE(X, stage, code)`; each `GET_SHADER_VARIANT(stage, X, code)`, also through a file's own macro that wraps it (`GBUFFER_..._CASE(..., code)`), directly or handed to a variant table the build generates (`#define RTX_SHADER_VARIANT_MATRIX_...(X) X(...) ...` in `<build>\src\dxvk\rtx_shaders\*.h`) |
| the shaders | `<tree>\<build>\src\dxvk\rtx_shaders\<code>.spv` (`OpDecorate` Binding and DescriptorSet, `OpVariable`, `OpTypePointer` and the image, sampler, sampled image, structure and acceleration structure types) |

Only descriptor set 0 is compared: the higher sets are the runtime's global bindless layout. A ray tracing hit, miss or
intersection shader (`closestHit`, `anyHit`, `miss`, `intersection` in its name) takes the layout of its pipeline's ray
generation pass, so for it only a binding whose type differs is reported, not one its own list leaves out.

**Output:** a `MISMATCH <code> (<class>, <file>): ...` line for each binding whose type differs from the layout's, or
that the layout leaves out, then a summary line. **Exit:** 0 when every declaration matches its shader; 1 when a
mismatch was found; 2 when the tree has no `rtx_shader_manager.h` or no compiled shader matched a declaration (a tree
that was not built). Reads only; writes nothing.

On the runtime of patches 0001-0142 it checks 716 declarations (of 719 compiled shaders: three have none) and finds no
mismatch; with 0141's `fork_rcas.spv` it found the one patch 0142 fixes:
`binding 0 is SAMPLED_IMAGE in the layout (TEXTURE2D(RCAS_INPUT)) and COMBINED_IMAGE_SAMPLER in the shader`.
Tests: [test_runtime_shader_bindings.py](tests/test_runtime_shader_bindings.py.md).
