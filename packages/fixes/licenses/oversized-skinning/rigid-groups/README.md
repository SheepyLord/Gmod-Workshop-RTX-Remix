# Rigid model groups of 32,768 vertices or more

[rigid-groups.patch](rigid-groups.patch) is the twenty-fourth native patch to the GPL-2.0 RTX fixes. It follows
[niknaks-fallback](../niknaks-fallback/README.md), whose `source` tree is `a882f07bcd48e1e3097aba5fb27f45ca2ffeb094`.
The twenty-four patches produce `f7570aba6037c7a0e1404263413c97a9702f1364`. [CI pins](../../../../../tools/ci/pins.json) ·
[Licence](../COPYING) · [ADR 0400](../../../../../docs/decisions/0400-rigid-model-groups-of-32768-vertices-or-more-drawn-on-the-hardware-path.md)

The RTX package draws studio models with `mat_softwareskin 1`, and Source's software draw refuses any group (one
material's geometry in one compiled strip group) of 32,768 vertices or more: `R_StudioDrawDynamicMesh` warns and
returns nothing. [The first patch of this tree](../Source.md) (ADR 0053) draws such a group, when it is hardware
skinned and has no flexes, through the hardware branch in a scope that borrows and puts back the renderer's state.
Before that draw it asks for a certificate made from the compiled VTX at mesh creation: every strip's own bone-state
changes must cover the palette slots its vertices use.

That certificate refused every vertex that names no bone, and studiomdl writes the vertices of a one-bone model (a
`$staticprop`) that way. So a rigid model's oversized group was never drawn under RTX, in any start, as a map's prop
or a client-side copy: on gm_frutiger_aero the globe (`models/aeromemory/sphere.mdl`, one group of 38,095 vertices),
both escalators (`incline0.mdl` and `incline1.mdl`, their `kiln` groups of 34,257 and 34,297) and the sculpture's
arms (`atlas_arms1.mdl`, 55,903). With `r_hwskin_debug 1` the module logged `Oversized strip palette certificate:
vertices=38095 strips=1 complete=0` and then `Skipping oversized HW mesh without safe draw state: unavailable model,
palette, strip data or D3D snapshot`. The same map's fish schools (61 and 97 bones) were certified and drawn.

A model of one bone has no palette: its hardware draw uses that bone's matrix as world matrix 0, which the draw hook
sets before every strip (`D3DTS_WORLD` is `D3DTS_WORLDMATRIX(0)`), with vertex blending off. No stale slot can reach
it. This patch:

- `NeedsPaletteCertificate(modelBones)`: the draw asks for a certificate only for a model of several bones. A one-bone
  model's oversized group enters the scope without one, also when its hardware data was built before the module
  loaded (the verified multiplayer start, which skips the module's model reload).
- `VertexBonesUsable(vertexBones, modelBones)`: the certificate takes a vertex that names no bone in a one-bone model;
  in a model of several bones every vertex still names one to three.

Everything else of the scope is unchanged: the renderer's software-skinning and lighting flags and the material's
software-skinning flag cleared for the draw and put back, a palette snapshot of the slots the draw may write (one
here), the unsafe static fallback skipped, at most 65,536 vertices (16-bit indices).

## Complete files

| File | Change |
|---|---|
| [HardwareSkinningHooks.cpp](source/HardwareSkinningHooks.cpp) | `VtxStripPalettesAreComplete`: a vertex through `VertexBonesUsable`; `GetAutomaticLargeMeshPaletteCount`: the certificate only when `NeedsPaletteCertificate` |
| [oversized_skinning_policy.h](source/oversized_skinning_policy.h) | `NeedsPaletteCertificate`, `VertexBonesUsable` |
| [rigid_groups_test.cpp](tests/rigid_groups_test.cpp) | The map's counts: the scope takes a rigid group of 32,768 or more and no certificate is asked for; models of 0, 2, 61, 97, 233 and 256 bones still need one; zero-bone vertices only in one-bone models; slot coverage unchanged |

## Built modules

Built with `tools/ci/build_modules.ps1 -Only fixes,fixes-classic` at the recorded settings of the
[optimised build](../optimised-build/README.md) (`Release` with the full-PDB property sheet), the twenty-four patches
checked against `fixes.patched_tree`:

| Module | Bytes | SHA-256 |
|---|---:|---|
| gmcl_RTXFixesBinary_win64.dll | 1,945,088 | `6765253996fa474f6626f6f94f8ee2817c6017bd40a90a77e377b2e618b856a4` |
| gmcl_RTXFixesBinaryMain_win64.dll | 1,937,408 | `782aca237d7f9864e65b3fa9ee72e55eb8e0249ddcdf65f8f12bc4b38e3a1cd6` |

The [offline test](../../../../../tools/tests/test_rigid_groups.py.md) checks the complete files against both sides of
the patch and that both places use the policy, and compiles the regression with MSVC.
