# pack_textures.py

Packs the textures of the RTX package while it is put together
([ADR 0750](../docs/decisions/0750-the-package-carries-its-shaders-and-textures-packed.md)): the DDS files of each Remix mod into
`textures-1.usdz` at the mod's top, and those of the night sky into one beside the renderer. The renderer reads them there from
runtime patch 0265 on, and a loose file of the same name still wins. [`texpack`](texpack/README.md) does the packing and compares every
texture with what comes back.

[`package_workshop.py`](package_workshop.py.md) `--pack-textures` calls it, which [`publish_workshop.py`](publish_workshop.py.md) and
[`build_package.py`](build_package.py.md) do because of `"pack_textures": true` in [`workshop.json`](workshop.json). By hand, on a package
folder that `package_workshop.py --out` wrote:

```powershell
python tools\pack_textures.py <package folder> [--texpack <texpack.exe>] [--cache <folder>]
```

| Textures | What happens |
|---|---|
| In a mod that the manifest calls `replace-owned` | Packed, and taken out of the folder and the manifest |
| In a `create-only` mod (`~gmod_topbr`) | Stay: a program or the player writes there |
| Those in `LOOSE` | Stay: a program opens them by name. [Its test](tests/test_pack_textures.py.md) looks for others in the repository's Lua and C++ |
| `native/payload/runtime/atmosphere/*.dds` | Packed |
| Its `*_4096*` files | Left out when they are, byte for byte, the large image without its largest level. The renderer makes them from that one |
| Cube maps, arrays, volumes and files that are no plain chain of levels | Stay, and are named in the result |

**The packer** is this checkout's `out\build\texpack\texpack.exe`. It is built first when it is missing or older than its source, in ten
seconds.

**The cache:** a finished archive is kept as `<key>.usdz`, where the key counts the packer's bytes and each texture's name and SHA-256, and
its hash is compared before it is used again. The package build keeps them in the main checkout's `out\workshop\textures`. One that no
build has used for 14 days goes.

**Reads** the package folder. **Writes** the archives into it, removes what is packed, updates `native\manifest.json` (by hand only: the
combiner writes its own), and the cache. **Exit:** 0 done, 1 with the reason. The same files give the same bytes.
