# test_niknaks_fallback.py

Checks the RTX fixes' NikNaks fallback ([ADR 0388](../../docs/decisions/0388-the-rtx-fixes-read-the-map-without-niknaks.md)):
the twenty-third native patch,
[niknaks-fallback](../../packages/fixes/licenses/oversized-skinning/niknaks-fallback/README.md), and the package's Lua
that stands in for NikNaks.

- `test_patch_order_and_tree`: the patch is the twenty-third in `tools/ci/pins.json`, after render-thread-vars; while it
  is the last, `fixes.patched_tree.source` is its tree; the README names the trees before and after it.
- `test_complete_files_match_both_sides_of_the_patch`: the folder's complete files are the patch's new side, and
  reversing the patch on them gives its old side.
- `test_the_module_registers_the_reader_and_lua_errors_never_unwind_through_it`: `GMOD_MODULE_OPEN` registers
  `RTXMapReader` after the startup asset bindings; the reader's callback runs through `PCall`, never `Call`; nothing
  opens a file by path; LZMA lumps go through tier1's `CLZMA`; no NikNaks file is named in the reader's sources.
- `test_standalone_regression` (MSVC x64): compiles and runs
  [map_reader_test.cpp](../../packages/fixes/licenses/oversized-skinning/niknaks-fallback/tests/map_reader_test.cpp)
  with `run_regression` from [test_fixes_native_inputs.py](test_fixes_native_inputs.py.md).
- `test_the_fallback_answers_as_the_fixes_expect` (LuaJIT): runs
  [niknaks_fallback_harness.lua](niknaks_fallback_harness.lua.md).
- `test_cl_rtx_keeps_loading_without_niknaks`: `cl_rtx.lua` no longer has a bare `require("niknaks")`; after the
  binary module is chosen and the normal-load marker is set, it tries NikNaks in a protected call, includes
  `remixlua/niknaks_fallback.lua` and installs it, all before `LoadSubAddons()`; `rtx_niknaks_fallback` is an archived
  client setting.
- `test_server_and_sub_files_do_not_stop_without_niknaks`: `sv_rtx.lua` tries NikNaks in a protected call and sends the
  fallback's file with the client files; the four client files that required NikNaks at their top do so only when
  `NikNaks` is unset; no part of `packages/` provides `includes/modules/niknaks.lua` and the fixes part has no NikNaks
  add-on (ADR 0389: on a server that blocks client Lua the verified multiplayer initializer hands `require("niknaks")`
  to the game's own `require`); the fallback's table sets `VERSION` and `Version` to 0, so a real NikNaks loaded after
  it takes over instead of stopping at its version check.

Usage, from `tools`: `python -m unittest discover -s tests -p test_niknaks_fallback.py -v`. Reads the repository only;
writes a scratch folder under `out/tmp` and removes it. Exit code 0 when every test passes or is skipped (no MSVC, no
LuaJIT); 1 otherwise.
