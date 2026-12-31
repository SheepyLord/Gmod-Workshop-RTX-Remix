# test_pack_textures.py

Tests for [`pack_textures.py`](../pack_textures.py.md) and [`texpack`](../texpack/README.md) with textures made here, under `out\tmp`. They
build `texpack.exe` first when it is missing, and are skipped where that is not possible.

```powershell
python -m unittest discover -s tools/tests -p test_pack_textures.py
```

| Test | Checks |
|---|---|
| a mod's textures come back from its archive | Long names, names with spaces, one level, several frames for a level: the folder, the manifest, the bytes that `unpack` gives, and the same archive from the cache and without it |
| what others write or open stays a file | `create-only` mods, a mod that the manifest does not name, `LOOSE` |
| a file that the renderer reads only loose stays | A cube map, an array, bytes behind the last level, no DDS file at all |
| the low tier's sky is left out only when it is the large one | One small image that is the large one's rest, and one that differs in a byte |
| a damaged archive is noticed | `verify` after one changed bit; a texture that is gone leaves no half archive |
| every texture that code names stays a file | Each DDS name in the repository's Lua and C++ that is a packed mod's texture is in `LOOSE` |
| the package is packed and its inputs count | `workshop.json`, and the publisher's list of inputs |
| the vendored zstd is its release | `third_party/zstd` and `runtime/base.json` name one version and commit |
