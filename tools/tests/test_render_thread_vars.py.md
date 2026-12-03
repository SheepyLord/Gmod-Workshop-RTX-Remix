# test_render_thread_vars.py

Checks the RTX fixes' twenty-second native patch,
[render-thread-vars](../../packages/fixes/licenses/oversized-skinning/render-thread-vars/README.md)
([ADR 0331](../../docs/decisions/0331-the-rtx-fixes-find-material-variables-off-the-main-thread-without-the-symbol-search.md)):

- `test_patch_order_and_tree`: the patch is the twenty-second in `tools/ci/pins.json`, after engine-lines; while it is
  the last, `fixes.patched_tree.source` is its tree; the README names the trees before and after it.
- `test_complete_files_match_both_sides_of_the_patch`: the folder's complete files are the patch's new side, and
  reversing the patch on them gives its old side.
- `test_no_material_lookup_bypasses_the_helper`: no patched source calls a material's `FindVar` or `FindVarFast`
  directly, nor `materials->FindMaterial(..., false)`; each includes `render_thread_vars.h`; the bind cache's `SamplerLookup` is reached only on the main thread;
  `GMOD_MODULE_OPEN` records the main thread before anything else; the parameter walk never calls `FindVar` and skips a material not precached; the material helper asks for a
  material off the main thread only when `IsMaterialLoaded` says the system has it.
- `test_standalone_regression` (MSVC x64): compiles and runs
  [render_thread_vars_test.cpp](../../packages/fixes/licenses/oversized-skinning/render-thread-vars/tests/render_thread_vars_test.cpp)
  with `run_regression` from [test_fixes_native_inputs.py](test_fixes_native_inputs.py.md).

Usage, from `tools`: `python -m unittest discover -s tests -p test_render_thread_vars.py -v`. Reads the repository
only; writes a scratch folder under `out/tmp` and removes it. Exit code 0 when every test passes or is skipped (no
MSVC); 1 otherwise.
