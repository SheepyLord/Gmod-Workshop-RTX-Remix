# test_rpai_contrast_and_alpha.py

Offline unit tests of the mmd-remix-pbr skill's additions of 2026-12-01 to 2026-12-07 (`skills/mmd-remix-pbr`),
made in the user's installed copy of the skill and copied into the repository on 2026-12-11: each class its own
level over a game's roughness, a game's fine print as relief and sheen, metallic kept sharp at class borders
(rpai 0.1.1), no albedo for an f0 lift that changes nothing, region rules' `"open": false`, a texture's `alpha`
setting, and `scripts/wuwa_maps.py`'s shared variant maps and channel-by-channel resize. Against the code before
the copy, every test but the publish without an alpha setting fails.

| Class | Cases |
|---|---|
| `AlphaSettingTests` | `usda.BLEND_TYPES` and `usda.ALPHA_TESTS` are the runtime's `BlendType` (0-10) and `AlphaTestType` (0-7) of `surface_shared.h`. `usda.alpha_inputs` writes `use_legacy_alpha_state = 0`, `blend_enabled`, `blend_type` and `alpha_test_type` (default `always`, 7) and a 0-1 `alpha_test_reference_value`; blend type 0 (`alpha`) still blends while `false`, `null` or no `blend` turns blending off; an unknown name, a number out of range, a boolean or float where an integer belongs, a reference outside 0-1 and a setting that is not an object raise `ValueError`. `usda.material_block` puts the inputs inside the shader, writes nothing without the setting and leaves it out of a material with subsurface scattering, which is opaque; `usda.write_model_layer` takes six-field tuples beside the old ones. |
| `PublishAlphaTests` | `cli.cmd_publish` writes a sheet's `alpha` setting found by the source file's name or, for a record without its source, by the key; it logs the setting as ignored on a sheet with subsurface scattering, writes no transparency input without a setting, and stops on a bad setting before any file or folder is written. |
| `RegionOpenTests` | `uvmask.apply_regions` opens a rule's selection by default, which erases a one-texel gold line, and with `"open": false` keeps it (with the one dilation as before). |
| `ContrastTests` | `compose.compose_maps` over an authored roughness: `rough_level` moves a class's median and keeps the print around it, `rough_gain` scales the print, both together compose, and another class stays byte for byte as it was; `rough_min` is a floor applied after a gain. A pattern height without the class keys changes nothing; `pattern` changes the normals only around the print and `pattern_rough` makes its raised parts smoother by `pattern_rough * h / 2`; `compose.pattern_slopes` has a median slope of 1 where the pattern is and is flat without one. A two-texel metal line is above 0.85 metallic (0.64 with the earlier blur) and nothing three texels away is metal. A class's `f0` publishes no albedo on a sheet without its texels, and lifts its own half where it has some. |
| `PatternMapTests` | `compose.load_or_make_raw` reads a texture's `pattern_map` (an authored kind `pattern`) as `128 + 32 * h`: 160, 96 and 128 give 1, -1 and 0. No AI runs: the normal and roughness are authored too. |
| `WuwaMapsTests` | `wuwa_maps.families` gives a part's colour variants (`Up01_D`, `Up02_D`, `Up_Switch_D`) the part's maps (`Up_N`) when they have none of their own, keeps a variant's own map, and finds nothing for a sheet without maps. `wuwa_maps.load_rgba` resizes each channel on its own, so a colour stays where a game map's alpha is 0 and an `_N` normal is not scaled by its roughness (`load_n`). |

```powershell
Set-Location tools; python -m unittest tests.test_rpai_contrast_and_alpha -v
```

`tools\test.ps1` runs it with the other tests in `tools\tests`. Besides the standard library it needs rpai's own
requirements numpy, SciPy and Pillow (the classes that use them are skipped when one is missing);
`AlphaSettingTests` and `PublishAlphaTests` need only the standard library. rpai's modules are imported from the
skill's `tool` folder and `wuwa_maps.py` from its `scripts` folder.

## Side effects

Writes only into a temporary folder under `out\tmp`, removed after each test. `cli.cmd_publish` runs with
`dds.encode` replaced by a stand-in that writes fixture files, so NVTT is not needed. No game, no network, no AI
models, no real `RPAI_HOME`.

## Exit codes

0 when every test passes, 1 otherwise (unittest's own codes).
