# test_runtime_shared_shaders.py

Reads runtime patch 0151 ([ADR 0456](../../docs/decisions/0456-shaders-with-the-same-spir-v-stored-once.md)): shaders with the
same SPIR-V are stored once in `d3d9.dll`.

- `test_an_array_is_named_after_its_contents`: the header writer's array is inline, guarded and named by its SHA-256, and the
  shader's own name refers to it.
- `test_a_changed_writer_writes_every_header_again`: the writer counts among the shader build's tools.
- `test_the_forks_own_test_is_there` and `test_no_later_patch_drops_it` read the whole series.

It compiles no shader; the fork's own `test_shader_header_sharing` does not compile with headers from the old writer. From
`tools`, run `python -m unittest tests.test_runtime_shared_shaders`. Exit 0 means all checks passed.
[Patch reader](runtime_patch_text.py.md)
