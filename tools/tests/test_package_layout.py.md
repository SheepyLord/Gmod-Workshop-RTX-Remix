# test_package_layout.py

Tests for [`package_layout.py`](../package_layout.py.md), the two package layouts
([ADR 0391](../../docs/decisions/0391-two-package-layouts.md)), against the rules the loader's reader applies
(`loader/core/src/package.cpp`; its own tests are [`test_layouts.cpp`](../../loader/tests/README.md)).

```powershell
cd tools; python -m unittest tests.test_package_layout
```

| Test | Checks |
|---|---|
| `NamesTests.test_layout_2_names` | `native/manifest.json` and `native/<x>` become `data_static/native-loader-package/<id>/manifest.json` and `.../<x>.dat`, case kept; a path outside `native/` is refused |
| `NamesTests.test_a_manifest_in_either_layout` | either layout's manifest, case aside; not the prefix's own `manifest.json`, a deeper one, a `.dat` one, the loader's display archive's `data_static/native-loader/packages/...` |
| `NamesTests.test_only_ascii_letters_fold` | `fold` lowers ASCII letters only, as the loader |
| `PresentTests.test_layout_1_and_ordinary_archives_present_every_name` | layout 1, and an archive with no manifest, present every name as stored |
| `PresentTests.test_layout_2_presents_its_folder_under_layout_1s_names` | only the package's folder, under layout 1's names; Garry's Mod's own content beside it is not presented; a folder spelled in other case is the same folder |
| `PresentTests.test_what_the_loader_refuses` | both layouts (three ways), two manifests, names without `.dat` (a file, a nested `manifest.json`, `.dat` alone), a file in another folder or in none, a `.dat` that stands for the manifest |
| `PresentTests.test_the_folder_is_the_manifests_id` | case aside; another id, none or not a string is refused |
| `VanillaChecksTests.test_names_off_the_whitelist_and_large_files_are_refused` | a layout-2 archive with Garry's Mod content passes; `native/manifest.json` is off the whitelist; a file one byte over 2,000,000,000 is refused |
| `VanillaChecksTests.test_data_past_4_gib_is_a_warning` | 4.5 GB of data is one warning, 3 GB none |
| `FolderTests.test_a_layout_1_folder_becomes_layout_2_by_renames` | every file keeps its bytes under its layout-2 name, `native/` is gone, `addon.json` stays; the folder's layout before and after |
| `FolderTests.test_a_taken_name_is_refused` | a file in the way is neither overwritten nor moved |
| `FolderTests.test_a_folder_with_no_manifest_has_no_layout_and_one_with_two_is_refused` | `folder_layout` is `None` without a manifest, layout 2 with one under the prefix, refused with two, and with layout 1's beside layout 2's |

Writes only a temporary folder under `out\tmp`, which it removes. Exit: unittest's.
