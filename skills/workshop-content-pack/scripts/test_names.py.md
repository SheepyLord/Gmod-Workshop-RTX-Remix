# test_names.py

Unit tests (standard-library `unittest`) of the naming rule, [model_names.py](model_names.py.md), and
of every script that refuses a tagged name: [mmdhl_pack.py](mmdhl_pack.py.md),
[pbr_mod.py](pbr_mod.py.md) and [check_pack.py](check_pack.py.md) here, and, when the mmd-remix-pbr
skill sits beside this one, its `hotloader_export.py`, `stage_pbr_mod.py` and `package_characters.py`.

```powershell
Set-Location <skills>\workshop-content-pack\scripts
$env:TEMP = $env:TMP = '<repo>\out\tmp'      # in the repository: scratch stays under out\
python -I -m unittest -v
```

`python -I -m unittest` discovers `test_*.py` in the current folder and puts that folder on `sys.path`
itself, so the isolated interpreter finds the scripts.

## What it checks

| Class | Cases |
|---|---|
| `RuleTests` | 29 tagged names refused (a game before, after or in brackets, a version, an edition, a rating, an author, a number, a pack word) and 30 plain names passed (ASCII, a number as part of the name, a hyphen, the middle dot, the Chinese form in brackets); the reasons name the tag; titles keep the `(Model Hotloader + RTX PBR)` suffix but not tags; slugs (`mmdhl_<n>_r18`, `<n>_2_0`, `pbr_<n>_wuwa` refused; `<n1>-<n2>-rtx` passed); descriptions flag only games; an unknown kind raises; `strip` takes the tags out (`New MMD Model` becomes `new model`) and leaves nothing `find` flags in any of the tagged or plain names; the two copies of `model_names.py` are byte-identical (skipped when mmd-remix-pbr is not beside this skill) |
| `PackerTests` | `mmdhl_pack.py` refuses a tagged item name, `--item` name, `--default-preset-name`, title and out folder with exit 1 and writes nothing; a title naming a game passes with `--keep-title`, which leaves the names checked; clean names reach its next check; `pbr_mod.py` refuses a tagged label or out folder, also with `--dry-run` |
| `CheckPackTests` | a tagged display name is an error, a warning with `--keep-name`; a plain one passes; a package title naming a game is an error, a warning with `--keep-title`; tagged folder names and package id give three errors; a description naming a game is an error |
| `SiblingScriptTests` | `stage_pbr_mod.py` (tagged `--dest`, tagged `--doc`), `package_characters.py` (tagged NAME) and `hotloader_export.py` (tagged `--title`; a tagged library name read from a fixture install) exit 1 before writing, and the game bridge is never started |

## Side effects and exit codes

Writes only into temporary folders (`tempfile`, which honours `TEMP`), removed afterwards; no game,
network or real install is touched. Exit 0 when every test passes, 1 otherwise (unittest's own codes).
