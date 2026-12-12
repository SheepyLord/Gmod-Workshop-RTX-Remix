# package_layout.py

The two layouts of a native-loader package ([ADR 0391](../docs/decisions/0391-two-package-layouts.md),
[PACKAGE_FORMAT.md](../docs/PACKAGE_FORMAT.md#layout-2-the-package-where-vanilla-garrys-mod-mounts-it)), for the tools
that write and read package archives the way the loader reads them (`nl::package` in
[`loader/core`](../loader/core/README.md)). A module, not a command: [`package_workshop.py`](package_workshop.py.md),
[`package_content.py`](package_content.py.md) and [`package_report.py`](package_report.py.md) import it.

| Layout | Where the package is | Who reads it |
|---|---|---|
| `native` (layout 1, the default) | `native/manifest.json`, `native/payload/...`, `native/root/...` | every released loader; vanilla Garry's Mod refuses the archive ("File not on whitelist: native/manifest.json") |
| `vanilla` (layout 2) | `data_static/native-loader-package/<id>/manifest.json`, byte for byte the same manifest, and `native/<x>` as `data_static/native-loader-package/<id>/<x>.dat` | loaders with ADR 0391; vanilla Garry's Mod mounts the archive (every name is `data_static/*.json` or `data_static/*.dat`) |

## What it offers

| Name | What |
|---|---|
| `NATIVE`, `VANILLA`, `LAYOUTS` | The layout names, as `--layout` takes them |
| `MANIFEST`, `PREFIX`, `SUFFIX` | `native/manifest.json`, `data_static/native-loader-package/`, `.dat` (the loader's `kManifestPath`, `kDataStaticPrefix`, `kDataStaticSuffix`) |
| `MAX_FILE_BYTES`, `MAX_DATA_BYTES` | 2,000,000,000 and 0xFFFFFFFF: the largest file vanilla Garry's Mod mounts in an archive, and the most data ([RESEARCH.md](../docs/RESEARCH.md#vanilla-garrys-mods-add-on-mount-and-the-two-package-layouts-2026-12-11-and-2026-12-12-adr-0391)) |
| `fold(name)` | ASCII letters lowercased, nothing else, as the loader compares names (`nl::paths::fold`) |
| `archive_name(path, id)` | Layout 2's name of a package path; `LayoutError` for a path outside `native/` |
| `is_manifest(name)` | A manifest's name in either layout (`nl::manifest::manifest_name`): `native/manifest.json`, or `manifest.json` in one folder directly under the prefix |
| `present(names)` | `(layout, folder, {presented name: stored name})` for a container's stored names, as the loader presents them: every name as stored in layout 1 (and in a container without a package); only the package's folder, under layout 1's names, in layout 2. `LayoutError` where the loader refuses the container: both layouts (a layout-1 manifest beside files under the prefix, or a layout-2 manifest beside files under `native/`), two manifests, a file under the prefix outside the package's folder, a file there other than `manifest.json` that is not `<name>.dat`, two files that stand for one name |
| `check_folder(folder, id)` | Layout 2's folder is the manifest's id, case aside; `LayoutError` otherwise |
| `check_vanilla(entries)` | For a layout-2 archive's `(name, size)` entries: every name on Garry's Mod's whitelist (`gmapack.WHITELIST`) and no file over `MAX_FILE_BYTES`, else `LayoutError`; returns the warnings: data past `MAX_DATA_BYTES`, which vanilla Garry's Mod refuses to mount while the loader still reads it |
| `to_vanilla(folder, id)` | Turns a layout-1 package folder into layout 2 in place, by renames (nothing is copied); `addon.json` and anything outside `native/` stay; a name in the way is a `LayoutError` and nothing of it is overwritten. Returns the new names |
| `folder_layout(folder)` | `(layout, folder)` of a package folder from its manifests alone, or `None` for none; `LayoutError` for both layouts' manifests or two under the prefix (the loader also checks the folder's other files) |

Side effects: only `to_vanilla` changes anything, inside the folder it is given. Tests:
[`tests/test_package_layout.py`](tests/test_package_layout.py.md).
