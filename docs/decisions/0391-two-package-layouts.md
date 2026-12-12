# 0391. Two package layouts: the loader also reads the one vanilla Garry's Mod mounts

- **Status** Proposed 2026-12-12, built on the branch `loader-layouts` and merged into `loader-update` (loader 1.1.0,
  [report](../handover/loader-update-report.md)): the loader side of the design the user chose on
  2026-12-11 ([vanilla-mount-design.md](../handover/vanilla-mount-design.md), option 1), for the next loader release,
  which only the user starts. Nothing is switched, deployed or published by it.
- **Scope** The loader (`nl_core`'s package reader and discovery, `nlctl manifest`); the package builders, behind a
  switch whose default writes what they wrote before (`tools/package_workshop.py`, `tools/package_content.py`,
  `tools/publish_workshop.py`, `tools/build_package.py`, the shared `tools/package_layout.py`); the readers of built
  packages (`tools/package_report.py`, the content-pack skill's `check_pack.py`).
- **Changes** the design's "the content packs keep the `native/` layout": they may switch too (below). The
  presentation of deployed Workshop packages ([ADR 0039](0039-native-package-addon-presentation.md)), keep-last-good
  ([ADR 0009](0009-startup-deployment-last-good.md)), content-only packages ([ADR 0027](0027-content-packages-from-any-subscription.md),
  [ADR 0111](0111-content-packages-only-from-subscribed-items.md)) and updates that keep or link unchanged files
  ([ADR 0312](0312-faster-unchanged-starts-and-package-updates.md)) stay as they are.

## Context

Every released loader (0.16.0, 1.0.4, 1.0.5) knows a package by one archive entry, `native/manifest.json` ("layout
1"). Vanilla Garry's Mod checks every name of an archive against its whitelist when it mounts it, refuses the whole
archive at the first name off it ("File not on whitelist: native/manifest.json") and shows the item as "Failed to
parse addon file"; in a vanilla start of the user's account 41 of 858 subscriptions were refused, every one a package
of this project. The design found that keeping the package under a whitelisted prefix, with `.dat` added to every
name but the manifest's, gives an archive vanilla Garry's Mod mounts by reading its index only, beside an ordinary
`lua/` part that can tell a player without the loader what is missing ("layout 2"). Released loaders cannot read it,
so it needs a loader that reads both layouts and a switch planned so that no player is stranded.

The user's decisions:

- 2026-12-11: option 1, one archive Garry's Mod mounts; "Prepare the loader update to make the loader be able to
  phase both kinds of addon layout. I will switch after weeks."; nothing in the main menu; the notice in game.
- 2026-12-11 and again 2026-12-12: the switch is theirs, at a time they choose, **for the RTX package and for the
  content packs** (map and model enhancements), where the design had the RTX package only.
- The loader reads both layouts for good, and the switch must not unpack again what is already deployed. In this
  update the builders keep writing layout 1 by default.

## Decision

1. **Layout 2.** A package's folder of its own, `data_static/native-loader-package/<id>/`, named after the manifest's
   `id`. The manifest is `<id>/manifest.json`, byte for byte as layout 1's `native/manifest.json` (its `files` keep
   their `native/` names), and every other file `native/<x>` is `<id>/<x>.dat`. Every name is on Garry's Mod's
   whitelist (`data_static/*.json`, `data_static/*.dat`). Anything else in the archive (the notice's `lua/` and
   `materials/`) is Garry's Mod's own content, which the loader does not present. Constants in
   `loader/core/include/nl/manifest.h`: `kDataStaticPrefix`, `kDataStaticManifest`, `kDataStaticSuffix`.
2. **A package is recognised** by `native/manifest.json` (layout 1) or by exactly one
   `data_static/native-loader-package/<id>/manifest.json` (layout 2), names compared with `paths::fold` (ASCII case
   folded) as everywhere in the loader. `manifest::manifest_name` says whether a name is either manifest;
   `discovery::lists_native_manifest`, the subscribed-content scan's test, accepts either. An archive with two
   manifests is still a candidate, so the loader says why it refuses it rather than passing over it in silence.
   Development folders hold either layout (`native/manifest.json`, or a `manifest.json` in a folder directly under
   `data_static/native-loader-package/`); a folder with neither keeps its candidate's problem, now naming both.
3. **The reader presents layout 2 under layout 1's names.** `package::Contents` decides the layout once from the
   stored names (`layout()`); in layout 2 `entries()` lists only the package's folder, as `native/manifest.json` and
   `native/<x>` for `<x>.dat`, and `read()` and `extract()` take those names and deliver them, the sink receiving the
   presented name. So `manifest::check_contents` (every listed file present with its size, nothing unlisted under
   `native/`), the content-only rules (`content::problem`), planning, deployment, the journal, activation and `nlctl`
   work unchanged. A layout-1 container, and one without a package, presents every name as stored, as before.
4. **What the reader refuses** (`package::load` throws, with the reason, and the container still reads as stored):
   - both layouts in one archive or folder: `native/manifest.json` beside a file under the prefix, or a layout-2
     manifest beside a file under `native/`;
   - two or more manifests under the prefix;
   - in layout 2, a file under the prefix outside the package's folder (in another folder, or directly under the
     prefix); a file in the folder other than its top `manifest.json` whose name is not `<name>.dat` (a nested
     `manifest.json`, `.dat` alone, a folder's `.dat`); two files that stand for one name (`manifest.json.dat`
     beside `manifest.json`);
   - a folder whose name is not the manifest's `id` (case aside), checked once the manifest is parsed, so that two
     packages never mount the same files in Garry's Mod.
5. **No unpack at the switch.** The journal names a package version by `id@manifest_sha256` (`package_set` in
   `deploy.cpp`) and records nothing of the archive's layout; the manifest's bytes are the same in both layouts; root
   files whose SHA-256 is unchanged are kept by their size and time; an exact payload folder is kept and unchanged
   payload files are linked from it. So the same manifest in the other layout is `unchanged` (nothing extracted;
   the journal alone is written, its package records taking the new archive's place, [ADR 0392](0392-an-account-switch-costs-what-changed.md)),
   and a new version in either layout extracts only the files whose bytes changed. Tests prove both directions
   (`loader/tests/test_layouts.cpp`, below).
6. **`nlctl manifest`** reads both layouts, prints a `layout` line for layout 2 and has `"layout"` (`native`,
   `data_static`) in `--json`.
7. **The builders write layout 2 behind a switch**, layout 1 by default and as before:
   - `package_workshop.py --layout vanilla` (the RTX package) and `package_content.py --layout vanilla` (content
     packs): the folder and the archive in layout 2, made from the layout-1 folder by renames. Before packing, every
     name must be on Garry's Mod's whitelist and no file over 2,000,000,000 bytes (refused otherwise); data past
     4 GiB is a warning, since vanilla Garry's Mod refuses to mount such an archive while the loader still reads it;
     `gmapack` packs with `--strict`; `nlctl` checks the folder and the archive.
   - The combiner's content digest counts layout 2 (layout 1's digest is unchanged), so switching an item is new
     content the publisher uploads.
   - `tools/workshop.json`'s `package.layout` (`"native"` when missing) is the RTX item's switch;
     `build_package.py --layout` overrides it for a local build.
   - The readers of built packages read both: the combiner's parts, `package_report.py` (a layout-2 file also has its
     `package_path`, and is a binary by it), `check_pack.py`.

## What the switch still needs (not built here)

1. The loader release that reads both layouts (the user's approval and a release).
2. The notice in the layout-2 package: the client Lua that offers the new loader to a player with no loader, or one
   too old to read layout 2, with its window and texts in the six languages (the design's "The notice"), and the
   update record naming the loader version layout 2 needs.
3. Layout 1 published for a while with the new loader's signed update record and `loader-release.json`. **Every**
   item's switch, content packs included, waits for that: a released loader keeps its **whole** last deployment when
   any deployed package's archive becomes unreadable to it (`keep_last_good_reason`, ADR 0009), so one content pack
   switched early also stops the RTX package's later layout-1 updates for its players until they update the loader.
4. The user's publishes of layout 2, item by item: the RTX item by `package.layout`, content packs by
   `package_content.py --layout vanilla` (the content-pack skill's builds). The six packs over 4 GiB stay refused by
   vanilla Garry's Mod in any layout unless split.

## Consequences

- A released loader and a layout-2 archive: a package it deployed is kept as it was (the update offers of 1.0.4 and
  1.0.5 and 0.16.0's reminder come from that deployment); a content pack it never deployed is not found.
- In a start of this loader, the presentation (ADR 0039) still replaces a deployed Workshop package's archive with
  its display archive, so the notice in a layout-2 archive runs only without the loader, or where the presentation
  cannot be prepared.
- After a switch that keeps the manifest under a new archive name, the `unchanged` start records the new archive's
  place in the journal (ADR 0392), so the presentation prepares the display archive from it; keep-last-good and the
  client module find the item by its folder, not the archive's name.
- The client module's server view hides `native/` from a server's Lua in the game's search paths
  ([ADR 0370](0370-the-server-view-answers-files-and-runstring-as-the-game-does.md)), not
  `data_static/native-loader-package/`; a layout-2 archive that Garry's Mod mounts itself shows those names. Left for
  the switch.
- Names are 32 bytes plus the id longer: the RTX package's longest is 195 characters in layout 2 (149 in layout 1);
  its 2,405 files hold 3,508,101,977 bytes of data, 786,865,318 bytes under vanilla Garry's Mod's limit, the largest
  593,163,264 ([RESEARCH.md](../RESEARCH.md#vanilla-garrys-mods-add-on-mount-and-the-two-package-layouts-2026-12-11-and-2026-12-12-adr-0391)).
- Tests: `loader/tests/test_layouts.cpp` (presentation, refusals, the manifest and content-only checks, discovery, a
  full deployment from layout 1, layout 2 and a layout-2 development folder with the same result, a content-only
  package from a subscription, the switch both ways with Workshop items under new archive names, start-up, an
  LZMA-wrapped layout-2 archive); `tools/tests/test_package_layout.py`, `test_package_workshop.py`,
  `test_package_content.py`, `test_package_report.py`, `test_check_pack_layouts.py`. Once by hand on 2026-12-12: the
  real RTX package built in both layouts and switched in a scratch game folder (`unchanged`, 0 operations, before
  ADR 0392 made such a start record the new archive's place), `nlctl
  plan` and `apply` on a subscribed layout-2 content pack and its switch back, and the reader checked against the Python
  rules on 4,000 random archives, LZMA-wrapped ones among them (RESEARCH.md).
