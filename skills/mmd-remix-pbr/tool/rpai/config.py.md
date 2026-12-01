# config.py

Paths and defaults.

Runtime data (venv, model weights, work files) lives in ``RPAI_HOME``
(default ``%USERPROFILE%\.rpai``) rather than beside the code: PyTorch's
DLLs fail to load from long paths (WinError 206), and work files are large.

Part of the `mmd-remix-pbr` skill ([SKILL.md](../../SKILL.md)); the full method and every option are in [tool/README.md](../../tool/README.md).

Run with the rpai venv's Python (`%USERPROFILE%\.rpai\venv\Scripts\python.exe`).

`Settings.emissive_adaptive_intensity` is a publish-time ratio to the fallback USD intensity per
unit scene luminance. Its default `25` is 4.5x the old eye emission at exposure 1, tuned in game on Robin
([ADR 0069](../../../../docs/decisions/0069-tuned-adaptive-eye-emission.md)); `0` disables adaptation. The top-level JSON setting and CLI flag share the same name and merge in
the usual order (extra settings, model preset, CLI). `emission_multiplier` rejects negative or
non-finite values. No class/texture-generation parameters change; cached maps remain usable.

Per-texture settings (`"textures": {"<sheet>": {...}}`) it documents: `max_size`, `presets`,
`normal_map`, `albedo_source`, and (2026-11-03) `rough_map` and `metal_map`: converted grey maps used
as the sheet's authored roughness and metallic (README, "The game's own maps"). `cli.py`'s
`generate` also reads (2026-12-01) `normal_convention` (`"DirectX"` or `"OpenGL"`: an authored normal
map's Y convention, set instead of measured) and `ai_detail` (the AI's normal and roughness kept as detail
over authored maps; README, "Fabric detail over a game's maps").

`Settings.uv_morphs` (2026-12-01) names the morphs whose switched triangles are also rasterised at their
morphed UVs, for a model that switches outfits by sliding UVs across an atlas (`pmx.with_uv_morphs`;
README, "Outfits switched by UV morphs").

`model_key(asset_id, english_name)` is the model's key: the English name without the naming rule's tags
(`scripts/model_names.py`'s `strip`, loaded from the skill's `scripts` folder by path), as a lower-case
slug of at most 32 characters, then `_` and the asset id's first 8 characters. A slug of only `new` and
`model` (the PMX editor's default English name) or nothing becomes `model`. `legacy_model_key` is the
key before 2026-11-17, which kept the tags; `cli.py` moves a model from it to the new key.

## Side effects

None: paths and defaults (`RPAI_HOME`, default `%USERPROFILE%\.rpai`). `model_key` reads
`scripts/model_names.py` once.

## Exit codes

None: a library module, imported by `rpai` (`tool/rpai/cli.py`), not run on its own.
