# test_runtime_shader_bindings.py

Tests [runtime_shader_bindings.py](../runtime_shader_bindings.py.md), the runtime build's check that every managed
shader binds what its C++ pipeline layout declares
([ADR 0428](../../docs/decisions/0428-shader-bindings-match-their-layout-on-amd.md), GitHub issue 45). Each test makes a
small runtime tree in a temporary folder: an `rtx_shader_manager.h` with the binding macros as the runtime writes
them, a header of binding numbers (a plain number, an expression of another name, a hexadecimal with a `u` suffix, a
binding list macro), a pass declared like the RCAS pass of patches 0001-0141, and SPIR-V modules written by the test
(`OpTypeImage`, `OpTypeSampledImage`, `OpTypeSampler`, blocks, an acceleration structure, names and decorations).

- `SpirvTests`: each kind of binding is read with its Vulkan descriptor type and name, the descriptor set is read, and
  a file that is not SPIR-V is refused.
- `ExpressionTests`: numbers, names, hexadecimal with suffixes and operators evaluate; an undefined name, a definition
  that never ends, a function-like value, a string and a call are refused (`ast`, never `eval`).
- `CheckTests`:
  - `test_the_rcas_mismatch_is_found`: a combined image sampler where the layout has `TEXTURE2D` is one mismatch, named
    with the macro and the shader's variable, and the command exits 1;
  - `test_a_shader_that_matches_passes`: patch 0142's bindings pass (exit 0);
  - `test_a_binding_the_layout_leaves_out_is_found`;
  - `test_bindless_sets_are_not_the_pass_layout`: sets 1 and up are not compared;
  - `test_hit_shaders_take_the_ray_generation_layout`: a hit shader's binding its list leaves out is not reported, a
    type it lists differently is;
  - `test_variants_by_macro_and_by_generated_table`: `GET_SHADER_VARIANT` directly, through a file's own wrapper macro
    and through a variant table in the build folder name the compiled shaders, each checked against the class's list;
  - `test_nothing_to_check_is_an_error`: a tree without compiled shaders, and a folder without
    `rtx_shader_manager.h`, exit 2.

From `tools`, run `python -m unittest tests.test_runtime_shader_bindings`. It needs no compiler or runtime tree and
runs on every platform. Exit 0 means all checks passed.
