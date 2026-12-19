# test_motion_reference.py

Runs [motion_reference_harness.lua](motion_reference_harness.lua.md) under LuaJIT, one scenario per test: which
sequence the Character Motion Importer (the Advanced MMD Animation Player) builds and plays a model from, the
`LookupRequiredReferenceSequenceInfo` and `LookupReferenceSequenceInfo` of its `sh_core.lua`
([ADR 0427](../../docs/decisions/0427-stock-half-life-2-models-dance.md)). Skipped without LuaJIT.

```powershell
python -m unittest tools.tests.test_motion_reference
```

| Test | Scenario | What it checks |
|---|---|---|
| `test_a_port_with_the_standard_reference_is_unchanged` | `mmd_port` | a Reference in the standard A-pose is used as before, with no fallback marks |
| `test_citizens_build_from_their_reference_with_the_arms_raised` | `citizen` | a Reference with the arms 10.5 degrees from down and no Referencef is used and marked `armsDown` (refused before) |
| `test_a_referencef_still_comes_first` | `referencef` | a model with a Referencef still builds from it |
| `test_hl2_npcs_build_from_their_ragdoll_sequence` | `hl2_npc` | no Reference and a delta idlenoise layer (flags 13588, as Alyx's): the ragdoll sequence, for the build and the pose |
| `test_combine_soldiers_build_from_their_ragdoll_sequence` | `combine` | no Reference and no idlenoise: the ragdoll sequence |
| `test_an_idlenoise_basis_is_kept` | `idlenoise_basis` | an Idlenoise that is a full pose stays the posing basis, and the build is still refused without a Reference |
| `test_a_model_with_no_pose_is_refused` | `no_pose` | neither Reference, Idlenoise nor ragdoll: refused |

**Exit:** unittest's. **Side effects:** none.
