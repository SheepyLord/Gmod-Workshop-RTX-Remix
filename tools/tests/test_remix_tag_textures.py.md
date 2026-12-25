# test_remix_tag_textures.py

Checks that the RTX package's tag textures keep their Remix hash at every Texture Detail
([ADR 0426](../../docs/decisions/0426-tag-textures-keep-their-hash-at-every-texture-detail.md)).

A tag texture is a small texture whose only job is a Remix hash: RTX Water draws its water surface with one tag per
water type and wave pattern, which its Remix mod replaces with a translucent water material, and binds a "hidden" tag
to the map's own water faces, which it registers as hidden; the Poolrooms remaster does the same for its water,
ceiling panels, void and caustics. Remix hashes a texture's top mip as the game uploads it (XXH64, seed 0). Garry's
Mod's Texture Detail below High (`mat_picmip` 1 or 2) drops the top mip of every texture without the VTF flag
`TEXTUREFLAGS_NOLOD`, so a 16x16 tag arrived as 8x8 with another hash, and the water drew as the tag's grey noise
(gm_poolrooms, 2026-12-18).

The test reads `packages/fixes` (each stored `.vtf.xz` decompressed; the tags' BGRA8888 7.2 layout is checked first):

- **Every tag ignores Texture Detail:** each VTF in RTX Water's `materials/rtx_water` and the Poolrooms remaster's
  `materials/poolrooms_rtx` has `TEXTUREFLAGS_NOLOD` (0x200). It fails on the tags published before ADR 0426 (30 of 30).
- **RTX Water's tags hash to their data:** XXH64 of each tag's top mip is the hash `cl_data.lua` registers for it,
  the two name the same tags, and each water type's tag (all but `hidden`, which has a category and no material) is a
  material of the mod layer `rtx-remix/mods/rtx_water/materials.usda`.
- **RTX Water's tags carry their file's CRC-32:** the `crc` `cl_data.lua` records beside each tag's hash is the
  CRC-32 of its stored VTF, which RTX Water's self-check compares with the file the game loads (GitHub issue 46,
  [ADR 0429](../../docs/decisions/0429-rtx-water-keeps-the-maps-water-faces-undrawn.md)); a tag regenerated or flagged
  again needs its CRC written too.
- **A halved tag has another hash:** the hide tag's 8x8 mip hashes to `0x2940A0EDAC0FB2DC`, the hash the PoC logged on
  gm_poolrooms' water at `mat_picmip 1`, not to its own.
- **The Poolrooms remaster's tags hash to their materials:** each tag's top mip is a material of
  `rtx-remix/mods/gm_poolrooms_rtx/materials.usda`, and its water tag is the `WATER_TAG_HASH` its `cl_main.lua` names.
- **XXH64 itself:** the test's standard-library XXH64 against the reference implementation's results for four inputs.

## Usage

```powershell
python -I -m unittest discover -s tools\tests -p test_remix_tag_textures.py
```

`tools\test.ps1` runs it with the other Python tests.

The loader workflow fetches the two tag folders from Git LFS. A remaining pointer is an error on GitHub Actions.
In a pointer-only developer checkout, `tag_bytes` checks a pointer's object ID and stored size against the package
index before skipping a test that needs the bytes. The XXH64 reference test still runs.

## Inputs, outputs, exit codes

Reads the files above; writes nothing. Exit code 0 when every check passes, 1 otherwise (unittest).
