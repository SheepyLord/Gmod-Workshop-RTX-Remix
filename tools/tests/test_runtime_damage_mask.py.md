# test_runtime_damage_mask.py

Checks runtime patch 0152 ([ADR 0443](../../docs/decisions/0443-a-damage-mask-per-draw-in-the-runtime.md), phase 1 of
GitHub issue 41's plan): a damage mask the game sets for its thread's draws, which the ray tracer reads at a surface's
own texture coordinates to cut the surface and darken its albedo while the material, and its PBR replacement, stay.
All checks read the patch text ([runtime_patch_text.py](runtime_patch_text.py.md)); the fork's own unit test,
`test_damage_mask.cpp`, runs in the runtime's build (`meson test`).

- `test_plain_exports`: the six `rtxmask_*` exports are declared, listed in `d3d9.def`, forwarded by the shim and
  defined, none of them in the Remix API; the API header's version, sizes and limit.
- `test_the_hotloaders_copy_of_the_c_types`: the Model Hotloader's natives include
  `packages/model-hotloader/source/mmdhl/native/rtx_damage_mask_api.h`, which must be byte-identical to the header
  the patch creates (phase 2, [ADR 0444](../../docs/decisions/0444-bullet-holes-painted-by-the-hotloaders-natives.md)).
- `test_the_draw_carries_the_threads_mask`: the mask is attached in `internalPrepareDraw` after the draw is known to be
  ray traced and before it returns, bound in `commitGeometryToRT` before `submitDrawState`; the thread-local mask; only
  draws with a texcoord buffer bind it; the slot is mixed into the preserve path's identity hash and dropped for mesh
  replacements.
- `test_surface_record_agrees`: the C++ packing and the Slang accessors agree on the high half of the texcoord bounds
  buffer's word and `flags0` bit 8; the bounds index's setter keeps the high half; the flag took the alpha state's
  padding byte.
- `test_shader_order`: in `opaque_surface_material_interaction.slangh` the mask is read before the texture-stage alpha
  operation, its alpha multiplies the opacity after it, the cut comes after the raytraced render target's opacity, the
  darkening after the albedo's gamma conversion; the cutoff 0.5 and the dissolve's material alpha.
- `test_like_a_dissolve`: the alpha rule after the MMD rule, opaque geometry flags kept, `FORCE_NO_OPAQUE`, the merged
  alpha state kept, opaque materials only, three opacity micromap checks and the merged BLAS's.
- `test_released_slots_wait_for_their_surfaces`: a destroyed mask's slot is freed after the instances are checked,
  four frames on; the device dropped in `onDestroy`; the frame-end hook.
- `test_fork_records`: the unit test and the source registered in meson, the fork's `docs/fork-touchpoints.md` section
  naming every upstream file the patch touches.

From `tools`, run `python -E -s -m unittest tests.test_runtime_damage_mask`. Exit 0 means all checks passed.
