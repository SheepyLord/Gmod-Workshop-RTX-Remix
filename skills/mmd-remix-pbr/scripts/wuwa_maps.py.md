# wuwa_maps.py

Turns a **Wuthering Waves** rip's own maps into rpai inputs for the PMX's sheets: a normal map, a
roughness map and (when the game has any) a metalness map per sheet, at the sheet's size and aligned
to it, plus the game's effect masks for region rules. Use it when the RTX fixes' imported game PBR does
not reach a character (no recorded source folder, sheets renamed or atlased by the modeller) or when the
character should get more than the game maps alone (polished gold, glowing crystals, class tuning).

The game's material instances (`Materials/MI_*.json`) name the maps it reads:

| Parameter | Map | Content |
|---|---|---|
| `MainTex` | `_D` | base colour; alpha is a toon mask, not coverage |
| `Normal_Roughness_Metallic` | `_N` | RG normal, **A roughness**, **B metalness** (0 everywhere on some characters, whose metal is matcap-only) |
| `TypeMask` | `_FTM` | shading types (outlines in alpha) |
| `RegionIDTex` | `_RGID` | per-region ramp and specular IDs |
| `R_Noise_A_Mask` | `_FX` | effect masks by channel (breathing light, the patterned "Second" overlay) |

The reading is the RTX fixes' (R23, ADR 0131), so both paths agree: roughness `clip(A, 0.08, 0.95)`,
metalness `smoothstep(B, 0.55, 0.80)`, the normal from RG with z rebuilt.

## What it does

1. For every sheet the PMX uses, finds which game `_D` maps it is made of: layouts 1x1, 2x1, 1x2 and
   2x2, and per tile the game base colour with the highest luminance correlation on 128 x 128
   thumbnails (from `--min-corr`, default 0.90, and a mean colour difference up to `--max-diff` 0.15).
   Among close candidates (within 0.10) one with an `_N` wins: a recolour variant without maps of its
   own (`Up11`) can otherwise beat the family whose UVs the sheet shares (`Up01`). A part's colour
   variants share its maps: `Up01_D` and `Up02_D` take `Up_N`, `Up_FTM`, `Up_RGID` and `Up_FX` when they
   have none of their own, and so does `Up_Switch_D`.
   Every map is resized channel by channel: Pillow resizes RGBA premultiplied by alpha, and a game map's
   alpha is data (the `_N` roughness, the `_FTM` outlines), so a sheet larger than its game map had its
   normal scaled by its roughness and its masks zeroed where alpha was 0.
2. For a sheet whose every tile has an `_N`, writes `<sheet>_normal.png` (RGB, z in blue),
   `<sheet>_rough.png` and, when any texel is metal, `<sheet>_metal.png`. A sheet with a tile that has
   no `_N` (Wuthering Waves hair has only a tiling `_HN`) gets nothing: rpai's own maps stay better
   there than a half-flat one.
3. With `--masks`: `<sheet>_fx_r.png` to `_fx_a.png` (the `_FX` channels above 0.5) and
   `<sheet>_ftm_a.png`, white where set, for region rules (`"mask"`).
4. Writes `wuwa_maps.json`: each sheet's layout, matched families with their scores and top
   candidates, the outputs, the roughness percentiles and metal share, and a ready `textures` block for
   the per-model preset with paths from `%USERPROFILE%`.

```powershell
& $py wuwa_maps.py --pmx <model.pmx> --out-dir %USERPROFILE%\.rpai\sources\<name>\wuwa --masks
```

Then, in the per-model preset, for each sheet with maps:
`"textures": {"<sheet>.png": {"normal_map": "<...>_normal.png", "rough_map": "<...>_rough.png", "presets": {...}}}`
with the sheet's classes at `normal` 1.0 (the game's relief at its own strength). A game's roughness
is used as made unless a class says otherwise (`rough_max` caps it, `rough_own` blends the class's own
`rough` over it; tool README, "The game's own maps"). Measured on one character (2026-12-01): the game puts gold
at 0.2/0.5 and crystals at 0.45, where a toon shader's matcap stood in for gloss, so those classes take
their own roughness while the fabrics keep the game's.

## Inputs and outputs

| Argument | Meaning |
|---|---|
| `--pmx` | the model |
| `--game` | the game's texture folder (default: `Textures` beside the PMX) |
| `--out-dir` | where to write (created; `%VARIABLES%` and `~` expanded) |
| `--sheets` | only these sheet file names (comma-separated) |
| `--min-corr`, `--max-diff` | the match thresholds (0.90, 0.15) |
| `--masks` | also write the `_FX` channel and `_FTM` alpha masks |

Writes only into `--out-dir`. Reads the PMX, its sheets and the game textures; changes nothing else.

Run with the rpai venv's Python (`%USERPROFILE%\.rpai\venv\Scripts\python.exe`): it needs numpy,
Pillow and rpai's PMX reader (it puts `tool/` on the path itself). Part of the `mmd-remix-pbr` skill
([SKILL.md](../SKILL.md)).

## Exit codes

| Code | Meaning |
|---|---|
| 0 | done (sheets without a game family are listed and skipped) |
| 1 | no game base colours (`T_*_D.png`) in the texture folder |
