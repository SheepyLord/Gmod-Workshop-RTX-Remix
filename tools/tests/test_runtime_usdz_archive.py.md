# test_runtime_usdz_archive.py

Runtime patch 0138 ([ADR 0340](../../docs/decisions/0340-textures-in-usdz-archives.md)): the runtime finds a DDS a
mod references in the `.usdz` archives at the mod's top folder and reads it where it lies.

- **The fork's own test** of the archive's directory (`tests/rtx/unit/test_usdz_archive.cpp`, rebuilt from the patch
  series with `rtx_usdz_archive.h`, compiled with MSVC by [runtime_patch_unit.py](runtime_patch_unit.py.md)):
  stored members found by the path a mod references them by, compressed, encrypted, duplicate and out-of-bounds
  members left out, ZIP64, several disks, damaged and foreign files refused.
- **The runtime reads what the packer writes:** an archive
  [texture_archives.py](../../skills/workshop-content-pack/scripts/texture_archives.py.md) packs is opened by a small
  probe compiled with the runtime's reader; every texture is found at the offset and size the packer wrote, under
  each spelling a mod may use (case, `\`, `./`), and a name it does not hold is not.
- **The patch:** `rtx_dds_file_parser.h` parses a DDS at an offset and length in its file; `DdsTextureData` maps
  only a member's bytes and gives offsets in the archive for RTX IO; an archived texture's hash is the path it is
  referenced by; `setSearchPaths` opens a folder's `.usdz` files beside its packages; `findAsset` looks a DDS up in
  them after the packages; the fork's `fork-touchpoints.md` and `meson.build` record the change.

```powershell
python -m unittest tests.test_runtime_usdz_archive      # from tools\
```

Needs the MSVC x64 Build Tools for the two compiled tests (skipped without them). Writes only under `out\tmp`.
Exit: unittest's.
