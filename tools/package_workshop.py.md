# package_workshop.py

Combines native packages into one package, so a single Workshop item can carry everything a
subscriber needs: the RTX Remix runtime and the RTX fixes, for example
([ADR 0016](../docs/decisions/0016-one-workshop-item-kept-current.md)).
[`publish_workshop.py`](publish_workshop.py.md) uses it; it also runs on its own.

```powershell
python tools\package_workshop.py --part out\packages\m5\runtime-b.gma --part out\fixes-pkg `
  --id gmod-rtx-remix --version 0.0.0-dev.1 --title "RTX Remix for Garry's Mod" --type effects --tag realism `
  --gma out\workshop\gmod-rtx-remix.gma
```

## Inputs

- `--part PATH`, at least twice. Each is a package folder (`native/manifest.json` beside the files,
  as `package_runtime.py --out` and `package_fixes.py --out` write it) or a `.gma` archive, which is
  read in place and never extracted whole. Either may be in layout 2
  ([`package_layout.py`](package_layout.py.md)): it is read as the loader reads it, by its package paths,
  and refused where the loader refuses it (both layouts, two packages, a folder not named after the id).
- `--id`, `--version`, `--name`: the combined package's identity.
- `--title`, `--description`, `--type`, `--tag`: written to `addon.json`. `gmapack` puts them in the
  archive header, and `gmpublish` takes the type and tags from there. `--tag` is repeatable, at most
  two; `--type` defaults to `tool`.
- `--out FOLDER` and/or `--gma FILE`; `--force` replaces an earlier one.
- `--layout native|vanilla` ([ADR 0391](../docs/decisions/0391-two-package-layouts.md)): `native`, the default,
  writes layout 1, `native/` (every released loader reads it; vanilla Garry's Mod refuses the archive), the same
  archive as before the option. `vanilla` writes layout 2, which vanilla Garry's Mod mounts and loaders with ADR 0391
  read: the manifest, byte for byte the same, as `data_static/native-loader-package/<id>/manifest.json` and every other
  file `native/<x>` as `data_static/native-loader-package/<id>/<x>.dat`, the folder (`--out`) as well as the archive.
  Before packing, every name is checked against Garry's Mod's whitelist and every file against its 2,000,000,000-byte
  limit (refused otherwise), and data past 4 GiB is a warning (vanilla Garry's Mod refuses to mount it; the loader
  still reads it); `gmapack` packs with `--strict`. The layout-2 folder and archive are checked by `nlctl`, which must
  be built with ADR 0391.
- `--pack-textures CACHE` ([ADR 0750](../docs/decisions/0750-the-package-carries-its-shaders-and-textures-packed.md)): packs the textures of
  the Remix mods and of the sky into archives, which a renderer with runtime patch 0265 reads
  ([`pack_textures.py`](pack_textures.py.md)). `CACHE` is a folder where finished archives are kept for the next build. Without the option
  every texture stays a file of its own.
- `--nlctl`: the `nlctl.exe` that validates the result (default: the built one in `out\build`, if
  any): the combined folder, and the packed archive as the loader reads it. `--no-validate` skips that
  check, for tests with partial manifests.

The combined `native/manifest.json` is written compactly, and a union over the loader's limit
(`MANIFEST_LIMIT`, 1 MiB, the loader's `kMaxManifestBytes`) is refused here instead of by every player's
loader (review finding 30 of 2026-11-16). The content digest is computed from the manifest's data, so its
formatting does not change it.

## How parts are merged

| Manifest key | Rule |
|---|---|
| `schema` | Every part must be schema 1 |
| `kinds` | United, in order |
| `requires_loader` | The highest `>=X.Y.Z` |
| `requires_remix` | True if any part has it |
| `files` | United. A path in two parts (compared without case) is refused |
| `remix` | At most one part may carry a runtime |
| `reshade` | At most one part may carry ReShade ([ADR 0028](../docs/decisions/0028-reshade-in-rtx-sessions.md)) |
| `root_files`, `module_overrides`, `patch_sets`, `module_dependencies` | Concatenated. The manifest parser then refuses overlaps and duplicates (a module two parts give dependencies for, for example) |
| `session_cvars` | United. The same variable with two values is refused |
| any other key | Refused: the tool does not know how to merge it |

Every file is copied from its part and checked against that part's manifest (size and SHA-256). A
mismatch stops the run before anything is written to `--out` or `--gma`. Before the first copy, every
part's file paths are checked as the loader takes them: under `native/payload/` or `native/root/`,
forward slashes, no empty, `.` or `..` segment, no drive, colon or control character, and inside the
staging folder once resolved (R3-008: an absolute path in a part's manifest had opened, and emptied,
that file outside the package).

Then every `.dll` and `.exe` in the combined folder is read with [`windows_imports.py`](windows_imports.py.md)
([ADR 0423](../docs/decisions/0423-the-runtime-ships-rtx-io-7-so-windows-10-can-load-it.md)): a static import of a function only Windows 11 has
stops the run, naming the file and the functions ("Windows 10 cannot load ..."), since Windows 10 refuses such a
file and everything that links it; a delay-loaded one is a warning. RTX IO 0.6.39557084's `rtxio.dll`, which the
runtime's `d3d9.dll` links, had taken every Windows 10 player's RTX on 2026-12-18.

## Outputs

- The package folder and/or the archive (packed by [`gmapack`](gmapack/gmapack.py.md)).
- A summary: id, version, file count and bytes, kinds, the parts, which `nlctl` validated it, and
  the archive's size and SHA-256.
  - The summary also has a **content digest**: the SHA-256 of the merged manifest without `version`
    and `name`, plus the Workshop metadata. Every file's SHA-256 is in that manifest, so two builds
    with the same digest deliver the same item. Layout 2 is part of the digest (layout 1's is the digest it
    always was), so switching the item to layout 2 is a change the publisher uploads.
  - `packed_textures`, with `--pack-textures`: how many textures and bytes went into how many archives, what stayed a file and what was
    left out because it is part of another file. The digest above counts the archives, not the files they were made from.
  - `layout` (`native` or `vanilla`), and `warnings` when there are any (they are also printed on stderr).
- Scratch goes to `out\tmp` and is removed afterwards.

Exit 0 on success, 1 when the parts cannot be combined, a file does not match, a texture cannot be packed or does not come back, a
native file imports a function only Windows 11 has, `gmapack` fails or `nlctl` refuses the result.

Tests: [`tests/test_package_workshop.py`](tests/test_package_workshop.py.md).

The combiner independently validates reserved recipe members of folders and prebuilt archives before writing them. The `--nlctl` reader must accept the strict document and its present signature. This check also runs with `--no-validate`, which controls the generic combined-manifest check.
