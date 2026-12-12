# test_check_pack_layouts.py

Tests the content-pack skill's [check_pack.py](../../skills/workshop-content-pack/scripts/check_pack.py.md) archive
check on both package layouts ([ADR 0391](../../docs/decisions/0391-two-package-layouts.md)): it finds the manifest
as the loader does, `native/manifest.json` (layout 1) or `data_static/native-loader-package/<id>/manifest.json`
(layout 2, which vanilla Garry's Mod mounts), and makes an error of what the loader refuses. The archives are small
GMAD files the test writes; `find_nlctl` is replaced so the check runs without `nlctl`, whatever is built.

| Test | Case |
|---|---|
| `test_layout_1_as_before` | a layout-1 content pack: no error, its content-only line, no layout line |
| `test_layout_2_is_read_and_named` | the same pack in layout 2 beside a notice script: no error, the content-only line, the layout line naming its folder |
| `test_what_the_loader_refuses_is_an_error` | a folder that is not the manifest's id, both layouts (two ways), two packages, no manifest |
| `test_a_native_payload_in_layout_2_still_needs_the_allowlist` | a runtime in layout 2 is no content pack: the kinds and native-settings errors |

```powershell
python -m unittest discover -s tests -p test_check_pack_layouts.py      # from tools\
```

Writes only temporary folders under `out\tmp` (AGENTS.md rule 9). Exit: unittest's.
