# test_runtime_packed_textures.py

Runtime patch 0265 ([ADR 0750](../../docs/decisions/0750-the-package-carries-its-shaders-and-textures-packed.md)): the renderer reads
packed textures from a mod's `textures-<n>.usdz` archives, and the sky's from one beside `d3d9.dll`.

```powershell
python tools/tests/test_runtime_packed_textures.py
```

- `test_the_renderers_reader_and_the_packages_packer`: compiles the renderer's reader and its own `test_packed_texture.cpp` from the patches
  ([`packed_unit.py`](packed_unit.py.md)), packs textures made here with [`texpack`](../texpack/README.md), and lets the reader compare
  every level of each with the loose file. Skipped where MSVC is missing.
- `test_the_sizes_are_the_packers`: the largest frame, the directory's mark and the zip method are the same numbers on both sides.
- `test_a_loose_file_comes_first`: a file that a player puts beside the archive wins.
- `test_live_reload_sees_a_new_loose_file`: with `rtx.texturemanager.hotReload`, a packed texture waits for a file of its name.
- `test_the_low_tiers_names_give_the_large_images`: `low.conf` still names the `*_4096` images, and the renderer reads the large one without
  its first level for them.
- `test_add_ons_ask_the_export_by_its_name`: the renderer, the engine guard and the material editor's bridge name one export.

Exit 0: all passed. Writes only under `out\tmp` and removes it.
