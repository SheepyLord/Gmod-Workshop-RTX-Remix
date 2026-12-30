# Surface PBR

[surface-pbr.patch](surface-pbr.patch) follows [renderer-change](../renderer-change/README.md) in the current fixes clients. It gives
the game's own textures relief, shine and metal ([ADR 0672](../../../../../docs/decisions/0672-surface-pbr-from-names-and-pictures.md),
[ADR 0673](../../../../../docs/decisions/0673-a-small-network-judges-pictures.md)).
[CI pins](../../../../../tools/ci/pins.json) · [Licence](../COPYING)

| File (`source/material_pipeline/to_pbr/`) | What |
|---|---|
| `surface_class.h` | What a surface is made of, from its names; each kind's recipe |
| `surface_vmt.h` | Reads a material file (patches, DX9 blocks) without the engine; tells community PBR formats |
| `surface_image.h` | VTF files; the texture hash as Remix computes it (XXH64) |
| `surface_net.h`, `.cpp` | The small network that looks at a picture; weighs its word against the names. Weights, and the numbers of a later network: `data_static/rtx_surface_net.dat` |
| `surface_maps.h` | Relief, roughness and metal of one texture |
| `surface_dds.h` | BC4 and BC5 files with mips |
| `surface_converter.h`, `.cpp` | Threads, the map's own list, reuse from the disk, the limits, the player's settings and corrections |

`to_pbr.cpp` keeps the older road for materials with a handler of their own (community PBR formats, see-through glass), reads the
player's `rtx_pbr` settings, publishes both together, and removes the files of the older world conversion only when the player asks for it.
`topbr_scope.h` is gone. `map_reader.h` can read only the names a map is made of.

[tests/surface_pbr_test.cpp](surface-pbr.patch) (in the patch) runs the converter on a small game in memory;
[`test_surface_pbr.py`](../../../../../tools/tests/test_surface_pbr.py.md) builds and runs it.
