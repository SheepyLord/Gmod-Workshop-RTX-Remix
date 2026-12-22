# tune_displacement.py

Tones down a mod's parallax displacement in place: none on model and decal textures, a cap on world
textures. Only the `displace_in` values of its text layers change; textures and every other input stay.

```powershell
python -I "$K\tune_displacement.py" --mod <B>\<map>_rtx --source "$C\<map item>\<file>.gma" `
  --source <*_dir.vpk> ... [--world-max 0.008] [--json <B>\displacement-report.json] [--dry-run]
```

## Why

Remix draws a material that has a height map and `displace_in` above 0 with parallax occlusion mapping, as if
the surface were `displace_in` times one texture repeat deep. A mod that sets one deep value (0.05, up to 0.145) on
nearly every material, props and decals included, draws floor tiles as stacked, smeared blocks and tears props along
their UV seams. This project's remasters keep 0.0006-0.008 on world floors and walls and no displacement on models
(remix-map-pbr, "Height maps").

## What it does

1. Names each material's game texture by its hash in the sources ([vtf_hash.py](vtf_hash.py.md), both hash
   functions): a texture under `materials/models/` is a model texture, one under `materials/decals/` a decal,
   anything else, or a material no source names, counts as world.
2. Rewrites each `float inputs:displace_in = <v>`: 0 for model and decal materials, `min(v, --world-max)` for world
   ones. The value belongs to the nearest `"mat_<16 hex digits>"` before it in the file, not to the prim whose braces hold
   it: a mesh replacement's own material that follows a material's block is changed as that material. Compare the count
   of a `--dry-run` with the mod's materials that have a height map. Each layer is rewritten atomically.

Prints how many materials of each kind changed and how many already were within the limits; `--json` lists every
change (kind, texture, old and new value).

## Exit codes

0 done (or a dry run); 1 refused (no `mod.usda`, a missing source); 2 bad command line.

Eight packs were tuned with `--world-max 0.008` in November 2026: 0-73 model, 0-32 decal and 6-231 world materials each.
Mods that bind height maps on few materials and show no parallax faults need no tuning. Tests:
[test_rekey_fit.py](test_rekey_fit.py.md). Written by Claude for this user; the standard library plus `xxhash` (through
vtf_hash), not third-party code.
