# test_rigid_hardware.py

Checks the RTX fixes' twenty-fifth native patch,
[rigid-hardware](../../packages/fixes/licenses/oversized-skinning/rigid-hardware/README.md)
([ADR 0401](../../docs/decisions/0401-props-cost-less-cpu-under-rtx.md)): a model of one bone is drawn on the engine's
hardware path even with `mat_softwareskin 1`, as in a start from the main menu.

- `test_patch_order_and_tree`: the patch is the twenty-fifth in `tools/ci/pins.json`, after rigid-groups; while it is
  the last, `fixes.patched_tree.source` is its tree; the README names the trees before and after it.
- `test_complete_files_match_both_sides_of_the_patch`: the folder's complete files are the patch's new side, and
  reversing the patch on them gives its old side.
- `test_the_hook_switches_the_bit_for_its_draw_only`: the `R_StudioRenderFinal` hook takes the software-skin byte from
  `RigidDraw::DrawByte` with the engine's byte (a nested draw's too) and the header's bone count, behind
  `r_hwskin_rigid`, puts the byte it found back in its `__finally` after the trampoline with the nesting state, and
  leaves the draw alone when the read faults.
- `test_the_switch_and_the_header_read`: `r_hwskin_rigid` is created on (`"1"`) and not archived (flags 0); the policy
  clears only bit `0x02` of byte `0x24` for a model of one bone; the lighting hook's `BoneCount` keeps its renderable
  check and shares `HeaderBoneCount`.
- `test_standalone_regression` (MSVC x64): compiles and runs
  [rigid_hardware_test.cpp](../../packages/fixes/licenses/oversized-skinning/rigid-hardware/tests/rigid_hardware_test.cpp)
  with `run_regression` from [test_fixes_native_inputs.py](test_fixes_native_inputs.py.md).

Usage, from `tools`: `python -m unittest discover -s tests -p test_rigid_hardware.py -v`. Reads the repository only;
writes a scratch folder under `out/tmp` and removes it. Exit code 0 when every test passes or is skipped (no MSVC); 1
otherwise.
