# test_runtime_rcas_bindings.py

Checks runtime patch 0142 ([ADR 0428](../../docs/decisions/0428-shader-bindings-match-their-layout-on-amd.md), GitHub
issue 45): the RCAS sharpening pass's shader declares its input as a texture and a sampler of their own, as its
pipeline layout in `rtx_fork_rcas.cpp` does (`TEXTURE2D(RCAS_INPUT)`, `RW_TEXTURE2D(RCAS_OUTPUT)`,
`SAMPLER(RCAS_LINEAR_SAMPLER)`). Its combined `Sampler2D` made AMD's driver refuse the pipeline, so on Radeon cards the
pass never ran and the post effects after it read an image nothing had written.

- `test_a_texture_and_a_sampler_of_their_own`: `Texture2D<float4> InColorTexture` at `RCAS_INPUT`, the output at
  `RCAS_OUTPUT`, `SamplerState LinearSampler` at `RCAS_LINEAR_SAMPLER`, and every tap sampled with that sampler.
- `test_the_combined_sampler_is_gone`: the patch removes `Sampler2D<float4> InColorSampler` and its sampling, and no
  later patch declares a combined `Sampler2D` in the shader again.
- `test_only_the_shader_changes`: the patch touches the shader only.

From `tools`, run `python -m unittest tests.test_runtime_rcas_bindings`. It reads the patch files only (no compiler)
and runs on every platform. Exit 0 means all checks passed. The check of every shader of a built tree is
[runtime_shader_bindings.py](../runtime_shader_bindings.py.md).
