# test_mmdhl_pack_props.py

Offline unit tests of the content-pack skill's packer and checker (`skills/workshop-content-pack/scripts`,
[mmdhl_pack.py](../../skills/workshop-content-pack/scripts/mmdhl_pack.py.md),
[check_pack.py](../../skills/workshop-content-pack/scripts/check_pack.py.md)) on a synthetic Model Hotloader cache the
test writes: one character (manifest, `model.bin`, one texture, library entry, terms record) and one static prop bundle
`static/assets/<sha256>.gmdl` with its library entry and terms record. "Character A" and "Character B" are
placeholders.

| Test | Case |
|---|---|
| `test_prop_item_after_the_character` | `--prop`: a `static` item after the character, listing only its bundle, with the props library's spawn scale and its terms; the bundle's packet is written; `check_pack.check_item` finds no error in either item |
| `test_damaged_bundle_refused` | a bundle whose SHA-256 is not its name is refused (exit 1) and nothing is written |
| `test_tagged_prop_name_refused_before_reading` | a prop name with a pack word is refused by the naming rule before anything is read |
| `test_unknown_prop_refused` | a prop id that matches no bundle is refused |
| `test_a_character_alone_packs_as_before` | without `--prop` the package holds the character alone, with its `--model-key` |
| `test_bundle_rule` | `check_pack.check_item`: a prop listing exactly its bundle, hashed as its id, passes; a wrong hash or an extra file is an error |
| `test_a_readme_with_a_local_path_is_refused` | `check_pack.check_item`: a readme in the terms that names a drive path is an error; a drive path in the embedded comment is only a warning, and a web address neither |

```powershell
Set-Location tools; python -m unittest tests.test_mmdhl_pack_props -v
```

`tools\test.ps1` runs it with the other tests in `tools\tests`. Standard library only; the packing tests need Windows
(`cabinet.dll`) and are skipped elsewhere.

## Side effects

Writes only into a temporary folder under `out\tmp`, removed after each test. No game, no network.

## Exit codes

0 when every test passes, 1 otherwise (unittest's own codes).
