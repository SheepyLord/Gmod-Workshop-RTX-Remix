# Textures in .usdz archives: Site 19 in one item (2026-12-05)

The user's question after the Site 19 item (Workshop 3850506859) went up with 11,994 loose files, which no released
loader deploys (its manifest, 1,897,809 bytes, is past their 1 MiB): "Could something be done so a loader change is
not needed and my addon can still be loaded?" Two ways were measured and offered: two items (445 bytes of manifest to
spare in the second) or one item with its textures in archives the runtime reads. The user chose **"One item,
archives"**. [ADR 0340](../decisions/0340-textures-in-usdz-archives.md); ADR 0339 (a 4 MiB manifest) stays bookmarked on
the local loader branch `loader-manifest-4mib`, no longer needed for Site 19.

## What changed

- **Runtime patch 0138** (`e40f22e1b` on the fork's `claude/usdz-textures`): a mod's folders may hold `.usdz`
  archives beside their `.pkg` packages; the runtime opens them with the folder (central directory only), looks a DDS
  up in them after the packages and reads it where it lies, through the partial DDS loader at the member's offset
  (only its bytes mapped; RTX IO offsets in the archive; its hash the referenced path's). Plain archives only: one
  disk, no ZIP64, stored members. `rtx_usdz_archive.h` depends on the standard library alone.
- **The content-pack skill**: `scripts/texture_archives.py` packs a mod folder's DDS into `textures-N.usdz` of at most
  1 GiB, as the USDZ specification asks (stored, 64-byte aligned, a USD layer first), verifies and lists them;
  `check_pack.py` counts an archived texture as present. SKILL.md: "A pack with more than about 6,000 files".
- **Site 19** (`out/site19-archives`, `build_archives.py`): the add-on and the USD layers as they were (the layers
  byte-identical to the container build's), the 11,985 textures written straight from the loose build into five
  archives (`r`: 1.07, 1.07, 0.52 GB; the map's mod: 1.07, 0.66 GB). Each member's CRC-32 matches the loose build's and
  its SHA-256 that build's manifest. The package: 14 files, a manifest of 3,276 bytes, 4,404,113,459 bytes, version
  `0.0.0-dev.202612050605+938005a0`. `check_pack.py`: 0 errors (`nlctl manifest` and `verify` pass).

## How it was checked

- The fork's `test_usdz_archive` (crafted archives: lookups by every spelling, members left out, ZIP64, disks, damage)
  and `test_dds_reader` (a DDS 1,000 bytes into a file: parsed at its offset, bounded by its length, its levels placed
  from its start) pass in `_CompUnitTest_x64`. The repository's gate compiles the first from the patch series and
  opens an archive `texture_archives.py` packs with the runtime's own reader: every texture where the packer put it
  ([test_runtime_usdz_archive.py](../../tools/tests/test_runtime_usdz_archive.py.md)). The packer and the checker:
  [test_texture_archives.py](../../tools/tests/test_texture_archives.py.md).
- **PoC, three sessions** (the PoC's own loader of 2026-11-24, `allow.local` with the branch's RTX package
  `0.0.0-dev.20261205061230+943d4bb7`, `d3d9.dll` `969cbd22`, and the archive build; the map's 17 Workshop dependencies
  mounted; the PoC's `config.json` put back byte for byte after each): the loader deployed the package (generation 28,
  30.6 s); the runtime mounted all five archives, 0 members left out; no texture went missing ("asset data cannot be
  found" never appears); the floor and the sidearm resolve to the container build's hashes (`0x5E7095EDE10C38B2`,
  `0xF9022F784EC74643`); PAS visibility on; a normal quit.
- **Load time:** `r` 946-989 ms and the map's mod 493-522 ms, against 870 ms and 471 ms for the loose builds in the same
  harness (whose textures the mod texture cache, ADR 0195, already knew) and 441 ms and 258 ms for the `.pkg` containers.
- **The picture:** the containment view and the sidearm with replacement materials off match the container build
  (mean difference 0.96 and 0.52 levels of 255). The tread plate does not: it is sharper in the container build. Measured
  as the floor's mean absolute Laplacian (`sharpness.py`): containers 15.7; archives 6.1, 6.2, 6.1 and the loose builds
  6.2, 6.2, 6.2 at 6, 20 and 45 s after the camera arrives. Archives draw exactly as loose files do; the containers
  uploaded every mip at once (their tail was the whole chain), while the pack's materials ask for streaming
  (`preload_textures = 0`). Sheets: `containers-vs-archives.jpg`, `tread-plate-crops.png`.
- **Why streamed floors stay soft** (not changed here): the shaders' sampler feedback picks the mip from the larger
  screen derivative (`calcMipLevelAccessedForSamplerFeedback`, `opaque_surface_material_interaction.slangh:444`), the
  isotropic level; anisotropic filtering samples up to four levels finer on a surface seen at a grazing angle, so
  streaming never loads what a floor uses. Every loose-texture mod has it.

## Published

- The RTX package with runtime patch 0138: `0.0.0-dev.20261205064303+a5ba69ee` from `main` `6dd2fe13` (the publish hook,
  "uploaded"; Steam took a 30.6 MB delta).
- Then the Site 19 item 3850506859, content only (`gmpublish update`, its page untouched): the archive build, 4,404,113,459
  bytes, SHA-256 `7b6c60b13a827f40e46ebf9cd10288a81af7effe0147b568da759e7b197fe950`, "Success!" (3.2 GB compressed).

## Not done or not tested

- The field game: the published packages reach it at its next starts (an RTX package update and a 4.4 GB item).
- RTX IO (off in the package) and the texture hot reload (off) were not run with archives; their offsets and file name
  are the archive's by design.
- An RTX package before patch 0138 draws the pack's materials without its archived textures; the item is uploaded after
  the RTX package that carries the patch.

## Files

`out/site19-archives`: `build_archives.py` and `build.log`, `build-summary.json`, the package and its inventory,
`run_poc.ps1`, `run_poc.py`, `probe.lua`, `probe2.lua`, `poc/` (the three sessions' logs and shots),
`compare_shots.py`, `sharpness.py` and their outputs. The fork commit is in the runtime worktree's
`claude/usdz-textures`.
