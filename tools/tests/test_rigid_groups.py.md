# test_rigid_groups.py

Checks the RTX fixes' twenty-fourth native patch,
[rigid-groups](../../packages/fixes/licenses/oversized-skinning/rigid-groups/README.md)
([ADR 0400](../../docs/decisions/0400-rigid-model-groups-of-32768-vertices-or-more-drawn-on-the-hardware-path.md)):
a one-bone model's group of 32,768 vertices or more is drawn on the hardware path without a strip certificate.

- `test_patch_order_and_tree`: the patch is the twenty-fourth in `tools/ci/pins.json`, after niknaks-fallback; while it
  is the last, `fixes.patched_tree.source` is its tree; the README names the trees before and after it.
- `test_complete_files_match_both_sides_of_the_patch`: the folder's complete files are the patch's new side, and
  reversing the patch on them gives its old side.
- `test_the_hooks_use_the_policy_at_both_places`: the certificate builder takes a vertex through `VertexBonesUsable`
  and no longer refuses every zero-bone vertex; the draw asks for a certificate only when `NeedsPaletteCertificate`,
  with its fingerprint, 65,536-vertex and first-strip checks kept; the inner hardware hook uploads a one-bone model's
  bone for an automatic draw; the policy's two rules and the 32,768 limit read as recorded.
- `test_standalone_regression` (MSVC x64): compiles and runs
  [rigid_groups_test.cpp](../../packages/fixes/licenses/oversized-skinning/rigid-groups/tests/rigid_groups_test.cpp)
  with `run_regression` from [test_fixes_native_inputs.py](test_fixes_native_inputs.py.md).

Usage, from `tools`: `python -m unittest discover -s tests -p test_rigid_groups.py -v`. Reads the repository only;
writes a scratch folder under `out/tmp` and removes it. Exit code 0 when every test passes or is skipped (no MSVC); 1
otherwise.
