# Package format (schema 1)

> Implemented in M2 by `loader/core/src/manifest.cpp` (`nl::manifest::parse`, `check_contents`) and
> tested in `loader/tests/test_manifest.cpp`. Change it only together with the code and tests, a
> note in [CHANGELOG.md](../CHANGELOG.md) and, for breaking changes, a new schema number.

A **package** is an ordinary `.gma` (GMAD v1-v3, plain or LZMA-wrapped like the Workshop's
`*_legacy.bin`) that contains `native/manifest.json`, or an unpacked **development folder** with the
same layout. Vanilla Garry's Mod refuses to mount such an archive at all, because `native/manifest.json` is not on its
whitelist; the loader reads the file directly.
Loaders from 1.1.0 on ([ADR 0391](decisions/0391-two-package-layouts.md)) also read
[layout 2](#layout-2-the-package-where-vanilla-garrys-mod-mounts-it), the same package under
`data_static/native-loader-package/<id>/`, which vanilla Garry's Mod mounts; loaders up to 1.0.5 read layout 1 only.
Archives are built with [`tools/gmapack`](../tools/gmapack/gmapack.py.md); container details are in
[tools/gmapack/GMA_FORMAT.md](../tools/gmapack/GMA_FORMAT.md) and [RESEARCH.md](RESEARCH.md) §5.

`nlctl manifest <file.gma|folder>` validates a package and prints its manifest.

## Layout

R20-A's combined RTX package also carries
`native/root/garrysmod/addons/nativeloader/resource/loader-release.json` as an ordinary companion
root file, covered by `files` and the existing add-on `replace-owned` policy. It contains only
`version` (MAJOR.MINOR.PATCH, optional SemVer prerelease) and `url` (the exact project release page
for that version), at most 1 KiB. This is the latest **published** loader release, hand-edited after
publication, not the package's `requires_loader` or development CMake version. No schema/key change:
old loaders still accept the package. Only the active allowlisted runtime owner's journaled,
unchanged record can produce an update reminder; mounted content aliases cannot. See
[ADR 0115](decisions/0115-released-loader-record-and-reminders.md).

```
native/manifest.json        what the package is and how to activate it (below), at most 4 MiB (1 MiB before ADR 0339)
native/payload/**           extracted to native-loader\packages\<id>\<version>_<generation>\  (runtime DLLs, configs)
native/root/<path>/**       deployed to <game root>\<path>, only in the allowed areas (below)
lua/**, materials/**, ...   normal GMod content; the loader ignores it (vanilla GMod refuses this whole archive: layout 2)
```

Paths compare without case, as Windows does; `gmad` lowercases them anyway.

## Layout 2: the package where vanilla Garry's Mod mounts it

Vanilla Garry's Mod checks every name of an archive against its whitelist when it mounts it and refuses the whole
archive at the first name off it: a layout-1 package is refused ("File not on whitelist: native/manifest.json",
"Failed to parse addon file" on the Addons page). Layout 2 keeps the same package where Garry's Mod takes every name
([ADR 0391](decisions/0391-two-package-layouts.md); loader 1.1.0 and newer read it, older ones only layout 1):

```
data_static/native-loader-package/<id>/manifest.json   the manifest, byte for byte as layout 1's native/manifest.json
data_static/native-loader-package/<id>/<x>.dat         the file native/<x> of layout 1, for every file but the manifest
lua/**, materials/**, ...                              Garry's Mod's own content (the in-game notice); the loader ignores it
```

- **The manifest does not change**: its `files` keep their `native/...` names, sizes and SHA-256 values, and its
  SHA-256, which names the package version in the journal, is the same in both layouts. The reader presents layout 2
  under layout 1's names, so every rule on this page applies to it as written, and a package deployed from one layout
  is unchanged when its source switches to the other: nothing is unpacked again, and a new version unpacks only the
  files whose bytes changed.
- **Recognised** by exactly one `data_static/native-loader-package/<id>/manifest.json` (names compare without ASCII
  case). `<id>` is the manifest's `id`, case aside.
- **Refused**: both layouts in one archive (`native/manifest.json` beside a file under the prefix, or a layout-2
  manifest beside a file under `native/`); two manifests under the prefix; a file under the prefix outside the
  package's folder; a file in the folder other than its top `manifest.json` that is not named `<name>.dat`; two files
  that stand for one name; a folder not named after the manifest's id. A development folder follows the same rules.
- **Garry's Mod's limits stay**: it refuses an archive holding a file over 2,000,000,000 bytes, or whose data passes
  0xFFFFFFFF bytes (4 GiB). The loader reads such an archive all the same; the builders refuse the first and warn of
  the second.
- **Built** by [`package_workshop.py`](../tools/package_workshop.py.md) and
  [`package_content.py`](../tools/package_content.py.md) with `--layout vanilla` (layout 1 is the default), which check
  every name against the whitelist; `nlctl manifest` reads both layouts and names layout 2.

## manifest.json

```json
{
  "schema": 1,
  "id": "rtx-remix-runtime",
  "name": "RTX Remix runtime for GMod x64",
  "version": "1.6.1+gmod.20261025",
  "kinds": ["remix-runtime", "root-files"],
  "requires_loader": ">=0.1.0",
  "files": {
    "native/payload/runtime/d3d9.dll": { "size": 338675200, "sha256": "4e6e…" },
    "native/payload/config/rtx.conf":  { "size": 161131,    "sha256": "a5d0…" },
    "native/root/rtx-remix/mods/base_mod/mod.usda": { "size": 2048, "sha256": "c890…" }
  },
  "remix": {
    "entry": "runtime/d3d9.dll",
    "rtx_conf_layers": ["config/rtx.conf"],
    "dxvk_conf_layers": [],
    "env": { "DXVK_LOG_LEVEL": "info" },
    "launch_args": ["-dxlevel", "90", "-nod3d9ex"],
    "prefer_system_vulkan_loader": true
  },
  "root_files": [
    { "path": "rtx-remix/mods/base_mod", "policy": "replace-owned" }
  ]
}
```

The manifest is strict JSON (RFC 8259, UTF-8, no comments, trailing commas or duplicate keys).
**Unknown keys are errors** at every level, so a typo cannot silently drop a setting.

| Field | Required | Rule |
|---|---|---|
| `schema` | yes | the integer `1` |
| `id` | yes | 1-64 characters of `a-z 0-9 -`, starting with a letter or digit; one active version per id |
| `name` | no | 1-128 bytes of UTF-8; defaults to `id` |
| `version` | yes | [Semantic Versioning 2.0.0](https://semver.org); compared by SemVer precedence, build metadata ignored |
| `kinds` | yes | non-empty, no repeats; `remix-runtime`, `lua-binary-module`, `root-files`, from loader 0.2.0 (M5) `lua-addon`, `patch-set`, `module-override`, and from loader 0.5.0 `reshade` |
| `requires_loader` | no | `">=MAJOR.MINOR.PATCH"`: the minimum loader version |
| `requires_remix` | no (loader 0.2.0) | `true`: the package only makes sense with a Remix runtime; in a start without an active runtime its add-on folders (`garrysmod/addons/<name>/`) are left out of GMod's searches, in memory ([ADR 0013](decisions/0013-rtx-only-addons-hidden-without-rtx.md)). Default `false` |
| `files` | yes | every file under `native/` except the manifest, each `{ "size": N, "sha256": "<64 lowercase hex>" }` |
| `remix` | with `remix-runtime` only | see below |
| `root_files` | for `root-files` / `lua-binary-module` / `lua-addon` | see below |
| `patch_sets`, `module_overrides`, `session_cvars` | M5, optional | RTX-session extras, see below |
| `module_dependencies` | loader 0.3.0, optional | files a binary module needs loaded before it, in every session; see below |
| `reshade` | loader 0.5.0, with `reshade` only | ReShade as a Vulkan layer for RTX sessions; see below |

`files` keys must pass the path rules (below), lie under `native/payload/` or `native/root/`, and be
unique without case. When a package is loaded, `check_contents` requires every listed file to be in
it with the listed size, and every file under `native/` to be listed: nothing native can ride along
unlisted. When a package is deployed, every file it places is checked while it is extracted: its
size, its CRC-32 in the archive and its SHA-256 here. A package that fails is not deployed
([ADR 0007](decisions/0007-transactional-deployment.md)). The SHA-256 of `manifest.json` itself
identifies the package version in the journal.

### `remix` (kind `remix-runtime`)

| Field | Rule |
|---|---|
| `entry` | path under `native/payload/`, listed in `files`, file name `d3d9.dll` (it is preloaded under that name) |
| `rtx_conf_layers`, `dxvk_conf_layers` | paths under `native/payload/` ending in `.conf`, listed in `files`; become lower layers below the user's own configs |
| `env` | names `DXVK_*` or `RTX_*` (`A-Z 0-9 _`, at most 64 after the prefix); values at most 1,024 printable ASCII characters |
| `launch_args` | only `-dxlevel N`, `-nod3d9ex`, `+mat_disable_d3d9ex N` (N: 1-3 digits) in schema 1, so a package cannot add commands such as `+exec`. A `+` variable the game archives (such as `mat_disable_d3d9ex`) is saved into `config.cfg` and reaches later sessions, RTX off included ([RESEARCH.md](RESEARCH.md) section 11) |
| `prefer_system_vulkan_loader` | boolean: preload System32's `vulkan-1.dll` first |

M4 applies `remix.entry` from the journaled versioned payload, validates its and the package layer
files' recorded sizes, and requires cwd=game root and an absolute DLL path below MAX_PATH. The
`rtx_conf_layers` / `dxvk_conf_layers` precede the user's environment lists (or root conf defaults);
from loader 0.6.0 the runtime reads them as byte-for-byte copies the bootstrap writes to
`native-loader/remix/rtx-<n>.conf` and `dxvk-<n>.conf` at each RTX start, so the lists stay within the
runtime's 259 characters whatever the package's id, version and layer names
([ADR 0036](decisions/0036-remix-layers-as-short-copies.md)). Other `env` entries fill only absent variables. `launch_args` fill only missing arguments, preserving
user values. After them the loader itself adds a borderless window the size of the primary display
(`-windowed -noborder -w W -h H`) unless the user chose a window mode; a package cannot ask for window
options ([ADR 0018](decisions/0018-rtx-sessions-in-a-borderless-window.md)). `prefer_system_vulkan_loader` loads System32 Vulkan before the runtime. Process changes
are reversible and preload is last; see [ADR 0008](decisions/0008-activation-at-startup.md).

### `root_files`

Each entry is `{ "path": "<relative to the game root>", "policy": "replace-owned" | "create-only" }`
(policy defaults to `replace-owned`). The files come from `native/root/<path>`, and `path` may name
a folder or a single file.

| Area | Kind needed | Policy |
|---|---|---|
| `rtx-remix/mods/<mod>/...` | `root-files` | either |
| `garrysmod/lua/bin/...` (binary Lua modules) | `lua-binary-module` | either |
| `garrysmod/data/<folder>/...` (seed data; not `native-loader`) | `root-files` | `create-only` (what the game writes there later stays the user's) |
| `garrysmod/addons/<addon>/...` (Lua add-on folders) | `lua-addon` | `replace-owned` ([ADR 0011](decisions/0011-lua-addon-folders.md)) |

Anything else is refused, including `bin/`, the game root itself (`rtx.conf`, `dxvk.conf`,
`user.conf`), `garrysmod/lua/autorun` and `garrysmod/cfg`. `garrysmod/cfg` holds Steam's own files,
and a package could recreate one that happened to be missing
([ADR 0014](decisions/0014-r1-hardening.md)).

In `rtx-remix/mods`, `garrysmod/data` and `garrysmod/addons`, every file must be inside a named
folder: `garrysmod/data/<folder>/<file>`, never `garrysmod/data/<file>`.

Root files may not overlap each other. Each must have files under `native/root/<path>`, every file
under `native/root/` must belong to one, and a declared `root-files` or `lua-binary-module` kind must
be used.

`replace-owned` means the path holds the package's file; `create-only` never replaces an existing
file. Ownership is tracked in the journal (`native-loader\state.json`,
[ON_DISK_LAYOUT.md](ON_DISK_LAYOUT.md)); from loader 0.6.0
([ADR 0035](decisions/0035-restore-automatically.md)):

- A file the loader placed at a `replace-owned` target that changed since is put back at the next
  start; the changed copy is kept in `native-loader\backup\edits\<transaction>\`.
- A file someone else placed at a `replace-owned` target with other content is taken over: kept in
  `native-loader\backup\originals\` and put back once no generation names its path (the package
  stopped placing it, or uninstall). With the right content it is adopted instead; once it changes,
  or a new version of the package differs from it, it is taken over the same way.
- At a `create-only` target, someone else's file is simply kept, and a file the loader created that
  changed since stays as it is and is reported.
- Older loaders left a changed file in place and stopped at someone else's.

### RTX-session extras (loader 0.2.0, M5)

Applied only in sessions where a runtime activates, so RTX off stays vanilla
([ADR 0010](decisions/0010-rtx-session-extras.md)). An older loader refuses manifests that use them.

```json
"patch_sets": [{ "module": "engine.dll", "patches": [
  { "name": "mod_loadlighting_hdr", "find": "ff90????????85c0742b", "offset": 0, "replace": "b80200000090" } ] }],
"module_overrides": [{ "module": "stdshader_dx6.dll", "file": "native/payload/shaders/stdshader_dx6.dll" }],
"session_cvars": { "r_3dsky": "0", "mat_softwareskin": "1" }
```

| Field | Rule |
|---|---|
| `patch_sets` | kind `patch-set`; `module` a lowercase DLL base name (`[a-z0-9_]+.dll`), each once; per patch: `name` `[a-z0-9_]{1,64}` unique in the package, `find` 1-256 bytes as lowercase hex pairs or `??` (not all `??`), `offset` (default 0) and `replace` (lowercase hex) entirely inside the matched bytes; at most 256 patches. The bootstrap writes a patch when the DLL is mapped, only if its pattern occurs exactly once across the module's sections, and only in `-insecure` sessions unless `config.json` sets `patch_sets.require_insecure: false`. The RTX package's seven reviewed render recipes are the exception: the loader applies them in every RTX session unless `patch_sets.allow_rtx_render_patches` is `false` ([ADR 0052](decisions/0052-scoped-rtx-multiplayer-bootstrap.md)) |
| `module_overrides` | kind `module-override`; `module` a lowercase DLL base name the game loads from `bin/win64` by full path; `file` a payload path listed in `files`, with the same file name. A load of exactly `<root>\bin\win64\<module>` by a game module loads `file` instead |
| `session_cvars` | console variable assignments run through a generated `cfg/nativeloader_session.cfg`: names `[A-Za-z0-9_]{1,64}` starting with `r_`, `mat_`, `cl_`, `gmod_`, `rtx_` or `studio_` (or `sv_cheats`), values `[A-Za-z0-9_.+-]{0,32}`, at most 256. The user's archived values are recorded first and put back at the next start without RTX |

`remix.launch_args` also accepts `-insecure` from loader 0.2.0.

### `module_dependencies` (loader 0.3.0, ADR 0024)

```json
"module_dependencies": [
  { "module": "garrysmod/lua/bin/gmcl_mmdhl_win64.dll", "load_first": ["garrysmod/lua/bin/mmdhl_runtime_win64.dll"] }
]
```

Windows looks for a module's static imports next to `gmod.exe` (`bin/win64`), not next to the
module, and the package format cannot place files in `bin/`. When a game module loads `module` (GMod's
`lua_shared.dll` does so for `require`), the bootstrap first loads each of `load_first` by its absolute
path, once per process. The module's import of the same base name then binds to that loaded file.

| Rule | |
|---|---|
| Paths | `module` and every `load_first` entry are `.dll` root files under `garrysmod/lua/bin/` that the package lists (`native/root/<path>`); kind `lua-binary-module` |
| Counts | 1-64 entries; each `load_first` 1-8 files, no repeats, never the module itself; a module once |
| Sessions | **Every session**, RTX or not: the package's files are on disk in every session, and another add-on (a Workshop copy of the same tool) may load the module without RTX |
| Reports | `status.json` `session.module_dependencies` names the modules; `session.json` `module_dependencies.loaded` records each file loaded first, with its result and Windows error |

An older loader refuses a manifest with this key (unknown keys are errors); packages that use it
declare `requires_loader` `>=0.3.0`.

### `reshade` (loader 0.5.0, ADR 0028)

```json
"kinds": ["reshade"],
"reshade": { "layer": "reshade/VkLayer_nativeloader_reshade.json" }
```

ReShade as a Vulkan layer, which the bootstrap enables in RTX sessions only, when `remix.reshade`
in `config.json` allows it ([ADR 0028](decisions/0028-reshade-in-rtx-sessions.md)). The RTX package
carries it from [`package_reshade.py`](../tools/package_reshade.py.md).

| Rule | |
|---|---|
| `layer` | a `.json` Vulkan layer manifest under `native/payload/`, listed in `files`; kind `reshade` needs the section and the section the kind |
| The layer manifest | read when the session starts: `layer.name` is `VK_LAYER_` and 1-64 of `A-Z a-z 0-9 _`, and `layer.library_path` names a `.dll` beside the manifest (`.\ReShade64.dll`); both files must be as deployed |
| One | the first deployed package with the section is used |
| Sessions | RTX only: the bootstrap adds the manifest's folder to `VK_ADD_LAYER_PATH` and the layer to `VK_INSTANCE_LAYERS`, and points ReShade at `native-loader\reshade` (`RESHADE_BASE_PATH_OVERRIDE`) |
| Reports | `status.json` `activation.reshade` |

An older loader refuses a manifest with this key; the ReShade part declares `requires_loader` `>=0.5.0`.

A package's own files are on disk in every session, RTX or not. Lua add-ons that only make sense with
Remix (the RTX fixes') belong in a package marked `"requires_remix": true`: without an active runtime
the bootstrap hides its add-on folders from GMod, so their Lua does not run
([ADR 0013](decisions/0013-rtx-only-addons-hidden-without-rtx.md)).

## Content-only packages (loader 0.4.0, ADR 0027)

A package needs no allowlisting when it holds content only. Then any player who subscribes to its
Workshop item gets it at the next start ([ADR 0027](decisions/0027-content-packages-from-any-subscription.md)).
Such a package may hold:

- kinds `root-files` and `lua-addon` only: no `remix`, `reshade`, `patch_sets`, `module_overrides`,
  `session_cvars` or `module_dependencies`, and no files under `native/payload/`;
- root files under `rtx-remix/mods/<mod>/` that are Remix data: `.usd .usda .usdc .usdz .dds .png .jpg
  .jpeg .tga .bmp .exr .hdr .mdl .json .txt`. Loaders up to 1.0.5 read a manifest of at most 1 MiB, which lists about
  6,600 textures (4 MiB from loader 1.1.0). A mod with more keeps them in `.usdz` archives at its top, which the
  runtime reads from patch 0138
  ([ADR 0340](decisions/0340-textures-in-usdz-archives.md)). Since patch 0265 their members may also be packed with Zstandard, as
  [`texpack`](../tools/texpack/README.md) writes them ([ADR 0750](decisions/0750-the-package-carries-its-shaders-and-textures-packed.md)). A
  pack that anybody may subscribe to keeps its textures stored: an older runtime finds nothing in a packed one, and the loader's reader
  of packages that stay in place takes only stored members;
- root files under `garrysmod/addons/<add-on>/` that GMod's Workshop whitelist takes (the table in
  gmad, also in [`tools/gmapack`](../tools/gmapack/gmapack.py.md)), and `addon.json`.
  [`package_content.py`](../tools/package_content.py.md) filters add-ons that way already.

The loader finds such a package by reading the index of every installed `.gma` for
`native/manifest.json`, or, from ADR 0391, layout 2's manifest. A package that holds anything else is skipped, with a
reason that says to list its item in `allow.workshop`, which then deploys all of it.

### Optional reader for the combined runtime

Loader 1.1.1 understands `"RTX_NL_GMA_MOUNTS": "1"` in the selected `gmod-rtx-remix`
runtime's `remix.env`. The companion runtime must implement the matching Win64 entry point.
This declaration gives a content-only pack no new permissions. Existing enhancements
need no manifest change. Uncompressed GMADs can supply ordinary 2D DDS files, top-level
`textures-<digits>.usdz` archives and `data_static/mmdhl/files/<sha256>.dat` packets
directly. Scripts, mod stages and package discovery files still deploy normally.
See [the reader and fallback rules](decisions/0595-read-workshop-enhancements-in-place.md).

## Path rules

Every path in a manifest, and every package path that is deployed, must pass `nl::paths::problem`:
relative and `/`-separated; at most 1,024 bytes and 255 per component; valid UTF-8 with no control
characters; no `\`, `:`, `< > " | ? *`; no empty, `.` or `..` components; no component that starts
with a space or ends with `.` or a space; no Windows device names in any folder or with any extension
(`con`, `nul.txt`, `com0`-`com9`, `lpt0`-`lpt9`, superscript ports, `conin$`, `conout$`); no `~`
followed by a digit (8.3 short names). These close escapes from the target folder and aliases of
other files on Windows.

The paths the loader deploys or loads must also be **ASCII**: the `files` keys, `root_files`
paths, `remix.entry` and the conf layers. NTFS compares names without case for every letter, but
the loader only for ASCII letters, so a non-ASCII name spelled two ways would make the loader's own
file look like someone else's. Added on 2026-10-27, before any package used schema 1.

## Project render recipes

The distribution package (`gmod-rtx-remix`, the runtime's owner) may list `native/payload/recipes/render-recipes.json` and its adjacent `.sig` in the ordinary schema-1 `files` table. Loader 0.16.0 deploys them as opaque payload. A loader that supports signed recipes authenticates the exact bytes and uses their labelled sets in an active RTX session. The manifest still carries the seven reviewed compatibility recipes. [Signed file format](decisions/0320-signed-project-files.md) · [Recipe schema and activation](decisions/0311-render-recipes-from-a-signed-file.md)

The distribution package may also list a released loader as its delivered update, in the same ordinary `files` table
with no new key or kind: `native/payload/loader/loader-update.json`, its adjacent `.sig` and the two DLLs under their
release asset names (`gmod-native-loader-<version>-winmm.dll`, `-wsock32.dll`). Loader 0.16.0 deploys them as opaque
payload and neither reads nor loads them, but checks their size and time at an RTX start like every runtime payload
file, so a changed file fails its RTX start until the next deployment puts it back. A loader with the updater offers
them through the same checks as GitHub's release record and passes over these four names at activation, so for it a
damaged file costs only the update. No other file may be under `native/payload/loader/` (the combined build refuses
one), and the build carries only a record a release key signed for `loader-update`. The input is the fixes part's `loader/` folder, imported only
from a published release by `tools/loader_update_release.py import`. [ADR 0323](decisions/0323-the-loader-update-delivered-with-the-rtx-package.md)

### Engine conditions and recipe limits

A signed set may include `when`, an array of zero to eight conditions. Each condition has `file` and exactly one of `contains` or `lacks`. `file` is a safe ASCII relative file path strictly below the game root's `bin/`. The search string is 1–64 printable ASCII characters and is matched as literal bytes. The loader reads each distinct file at most once per selection, through a single pinned file handle, with a 64 MiB limit. Every condition must hold. A missing, oversized or unreadable input makes the set inapplicable. An omitted or empty `when` is unconditional. The signed-document limits are 256 KiB, 64 sets, 1,024 patches in total and **32 patches across all sets naming one module**, including excluded sets. Signed groups apply only to `bin/win64/<module>`. Schema-1 manifest limits continue to govern the fallback groups. The initial document has seven recipes for each engine line, including the three shared recipes in both lines. [ADR 0311](decisions/0311-render-recipes-from-a-signed-file.md)

The indexed file is `packages/fixes/recipes/render-recipes.json`, signed by the development key `project-dev-1` and the
release key `project-release-recipes-1` (`render-recipes.json.sig` beside it). `tools/recipe_inputs.py` checks both with
the build's `nlctl check-recipes` before `tools/inputs.py import`, the fixes builder or the combiner store them; a private key or a stale signature at
the signature's name stops the build. [Input checks](../tools/recipe_inputs.py.md)
