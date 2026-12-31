# test_niknaks_fallback.py

Checks the RTX fixes' map reader ([ADR 0388](../../docs/decisions/0388-the-rtx-fixes-read-the-map-without-niknaks.md)):
the twenty-third native patch,
[niknaks-fallback](../../packages/fixes/licenses/oversized-skinning/niknaks-fallback/README.md). The Lua over the reader,
the fixes' map interface, is checked by [test_rtx_map.py](test_rtx_map.py.md)
([ADR 0390](../../docs/decisions/0390-the-rtx-fixes-own-map-interface.md)).

- `test_patch_order_and_tree`: the patch is the twenty-third in `tools/ci/pins.json`, after render-thread-vars; while it
  is the last, `fixes.patched_tree.source` is its tree; the README names the trees before and after it.
- `test_complete_files_match_both_sides_of_the_patch`: the folder's complete files are the patch's new side, and
  reversing the patch on them gives its old side.
- `test_the_module_registers_the_reader_and_lua_errors_never_unwind_through_it`: `GMOD_MODULE_OPEN` registers
  `RTXMapReader` after the startup asset bindings; the reader's callback runs through `PCall`, never `Call`; nothing
  opens a file by path; LZMA lumps go through tier1's `CLZMA`; no NikNaks file is named in the reader's sources.
- `test_standalone_regression` (MSVC x64): compiles and runs
  [map_reader_test.cpp](../../packages/fixes/licenses/oversized-skinning/niknaks-fallback/tests/map_reader_test.cpp)
  with `run_regression` from [test_fixes_native_inputs.py](test_fixes_native_inputs.py.md), on this patch's own copy of the
  reader. The reader as the module is built today is compiled and checked by
  [test_leftover_edges.py](test_leftover_edges.py.md).

Usage, from `tools`: `python -m unittest discover -s tests -p test_niknaks_fallback.py -v`. Reads the repository only;
writes a scratch folder under `out/tmp` and removes it. Exit code 0 when every test passes or is skipped (no MSVC); 1
otherwise.
