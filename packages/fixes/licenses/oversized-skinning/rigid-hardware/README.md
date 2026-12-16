# Rigid models on the hardware path

[rigid-hardware.patch](rigid-hardware.patch) is the twenty-fifth native patch to the GPL-2.0 RTX fixes. It follows
[rigid-groups](../rigid-groups/README.md), whose `source` tree is `f7570aba6037c7a0e1404263413c97a9702f1364`. The
twenty-five patches produce `e3480b603c39a57c2036cfbfa421c019aeb21745`. [CI pins](../../../../../tools/ci/pins.json) ·
[Licence](../COPYING) · [ADR 0401](../../../../../docs/decisions/0401-props-cost-less-cpu-under-rtx.md)

The RTX package's session settings hold `mat_softwareskin 1`. In a start with cheats on (a map from the console or the
command line) studiorender therefore skins every model on the CPU each frame and draws it from a dynamic vertex
buffer in world space. A model of one bone (a `$staticprop`: every static prop and most props) has nothing to skin:
the engine's hardware path draws it from its static vertex buffer with the bone's matrix as the world matrix, which is
how every model is drawn in a start from the main menu, where GMod's New Game puts `mat_softwareskin` back to 0.

On gm_frutiger_aero (3,738 static props) at 3840x2160 the skinning took most of Source's render thread (182 ms of a
292 ms frame in `studiorender.dll`), and the runtime hashed every prop's rewritten vertices again each frame. This
patch:

- `RigidDraw::DrawByte(enabled, modelBones, engineByte)` ([rigid_draw_policy.h](source/rigid_draw_policy.h)): a model
  of exactly one bone draws without studiorender's software-skin bit (config byte `0x24`, bit `0x02`, the layout ADR
  0400 measured); every other model, and one whose bone count is unknown, keeps the engine's byte.
- The `R_StudioRenderFinal` hook sets that byte for the model's draw and puts the byte it found back in its
  `__finally`. A nested draw starts from the engine's byte (a thread-local), not from its caller's.
- `StudioDrawPolicy::HeaderBoneCount` reads the bone count from studiorender's own header pointer;
  `StudioDrawPolicy::BoneCount` (the lighting hook's, which also needs a renderable) now calls it, unchanged otherwise.
- `r_hwskin_rigid` (default 1, not archived) switches it; 0 skins rigid models on the CPU as before.

Multi-bone models (characters, NPCs, ragdolls, the fish schools) keep the software path of a console start, and a
start from the main menu is unchanged: there the bit is already clear.

## Complete files

| File | Change |
|---|---|
| [HardwareSkinningHooks.cpp](source/HardwareSkinningHooks.cpp) | `R_StudioRenderFinal`: the software-skin byte of the policy for the draw, put back after it |
| [rigid_draw_policy.h](source/rigid_draw_policy.h) | New: `ConfigSoftwareSkinByte`, `SoftwareSkinBit`, `DrawByte` |
| [studio_draw_policy.h](source/studio_draw_policy.h) | `HeaderBoneCount`; `BoneCount` calls it after its renderable check |
| [globalconvars.cpp](source/globalconvars.cpp), [globalconvars.h](source/globalconvars.h) | `r_hwskin_rigid` |
| [rigid_hardware_test.cpp](tests/rigid_hardware_test.cpp) | The policy over every byte value and the bone counts of the map's models; the header read with and without a renderable |

## Built modules

Built with `tools/ci/build_modules.ps1 -Only fixes,fixes-classic` at the recorded settings of the
[optimised build](../optimised-build/README.md) (`Release` with the full-PDB property sheet), the twenty-five patches
checked against `fixes.patched_tree`:

| Module | Bytes | SHA-256 |
|---|---:|---|
| gmcl_RTXFixesBinary_win64.dll | 1,946,112 | `33468ac9d93f23f974f2df90afe2a5f10566a858a75073640b5448d108908087` |
| gmcl_RTXFixesBinaryMain_win64.dll | 1,937,920 | `a211db8704a751de5be5de948383da2901bb703493788f2d4514d20488e643a2` |

The [offline test](../../../../../tools/tests/test_rigid_hardware.py.md) checks the complete files against both sides
of the patch, the hook's use of the policy and its restore, the switch, and compiles the regression with MSVC.
