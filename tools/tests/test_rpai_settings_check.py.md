# test_rpai_settings_check.py

Offline unit tests of rpai's check of settings files (`skills/mmd-remix-pbr`, `config.check_settings`, 2026-12-21): a
key, class or setting nothing in rpai reads stops the run instead of being passed over in silence.

| Class | Cases |
|---|---|
| `CheckTests` | Every preset under `tool/presets` loads. An unknown key in a class, at the top level or in a sheet's own `presets`, is named with the file, the class, the key and the nearest known one (`rough_lvl`: `rough_level`); every slip of a file is reported at once. Unknown classes, `_materials` pins to an unknown class or without a material index, pins inside one sheet (never read there), sheet settings (`rough_maps`), region keys (`stat`), region classes, and a region rule without a sheet or a class. `doc` and underscored keys are notes. A slip in an included file names that file. `cli.main` ends with the message, not a traceback. |
| `KnownNamesTests` | `classify.CLASS_KEYS`, `config.TEXTURE_KEYS` and `config.REGION_KEYS` hold what `cli.py`, `compose.py`, `config.py` and `uvmask.py` read by a literal name (from their syntax trees), and nothing that no code names; the built-in classes use known keys. |

```powershell
Set-Location tools; python -m unittest tests.test_rpai_settings_check -v
```

`tools\test.ps1` runs it with the other tests in `tools\tests`. Standard library only.

## Side effects

Writes only into a temporary folder under `out\tmp`, removed after each test. No game, no network, no AI models.

## Exit codes

0 when every test passes, 1 otherwise (unittest's own codes).
