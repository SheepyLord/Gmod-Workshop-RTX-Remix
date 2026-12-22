# test_rpai_fabric_and_morphs.py

Offline unit tests of the mmd-remix-pbr skill's additions of 2026-12-01 (`skills/mmd-remix-pbr`): outfits
switched by UV morphs, fabric detail over a game's own maps, the region rules' `mask` image (2026-11-17),
and the texture signatures that decide what `rpai generate` makes again.

The PMX fixture is written by the test: a PMX 2.1 in UTF-16 with one additional UV, every vertex deform
kind, an IK bone with an inherited rotation, fixed and local axes and an external parent, and every morph
kind the readers step over (UV, vertex, material, additional UV, bone, group, nested group, a group that
holds itself, flip, impulse).

| Class | Cases |
|---|---|
| `UvMorphTests` | `pmx.read_pmx` reads the fixture as written. `pmx.read_uv_morphs` expands a group to the UV morphs it holds with the weights multiplied (nested groups too, and a group that holds itself ends), leaves out vertex, additional-UV, bone, flip and impulse morphs, and raises `KeyError` for a name the model lacks. `pmx.with_uv_morphs` adds, after each material's own triangles, a copy of every triangle whose three vertices a morph moves (not one partly moved), at the morphed UVs and the same positions, keeps material order and names, leaves the source model as it was, and returns the model itself without morphs. `uvmask.rasterize` then covers the half of the sheet a morph slides onto, which it left to the gutter fill before. |
| `BakeMorphTests` | `scripts/bake_morph.py` applies a group to a copy: UV morphs (at the group's weight), vertex morphs and material morphs (multiplied and added, the alpha clamped), reports the additional-UV and bone morphs it skips, sets the group's own weights to 0, and gives the copy the new name; it refuses an unknown morph (exit 1), the source as the output and a short command line (exit 2). |
| `SignatureTests` | `cli._signature` of a sheet that uses none of the new keys equals the signature before 2026-12-01 (rebuilt in the test from the earlier payload), with and without region rules, a normal map and authored maps, so updating rpai regenerates nothing; `ai_detail`, `normal_convention`, a model's `uv_morphs` and a region rule's `mask` (its size and time, and a missing file) each change it. |
| `MaskRuleTests` | `uvmask.apply_regions` limits a rule with a `mask` to the mask's white texels, resized to the class map, with `%VARIABLES%` expanded in the path (`rule_mask_path`); a missing mask raises `FileNotFoundError`. |
| `FabricDetailTests` | `compose.compose_maps` over authored maps: the roughness is used as made, `rough_max` caps it and `rough_own` blends the class's own `rough` over it; a `weave` and `grain` change the normals of their class only and leave the roughness alone without `weave_rough`. `weave_height` and `grain_height` are deterministic with zero mean and unit spread, and `unit_slopes` has a median slope of 1. |

```powershell
Set-Location tools; python -m unittest tests.test_rpai_fabric_and_morphs -v
```

`tools\test.ps1` runs it with the other tests in `tools\tests`. Besides the standard library it needs rpai's
own requirements numpy, SciPy and Pillow (the classes that use them are skipped when one is missing);
`BakeMorphTests` needs only the standard library, like the script. rpai's modules are imported from the
skill's `tool` folder and `bake_morph.py` from its `scripts` folder.

## Side effects

Writes only into a folder under the repo's `out\tmp`, whatever `TEMP` says, removed after each test. Sets the
environment variable `RPAI_TEST_MASKS` for one test, restored after it. No game, no network, no AI models,
no real `RPAI_HOME`.

## Exit codes

0 when every test passes, 1 otherwise (unittest's own codes).
