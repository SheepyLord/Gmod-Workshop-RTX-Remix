# uvmask.py

Rasterise PMX material classes into texture space.

Every material's UV triangles are drawn into a class-id image the size of the
generated maps, lowest priority first (classify.PRIORITY), so the texels of a
shared atlas learn which kind of surface they belong to. Texels no triangle
covers take the nearest covered class, so mip levels and bilinear filtering
never pull in an unrelated default along island borders.

`apply_regions` then reclassifies parts of a sheet by rules: classes (`within`), a UV rectangle, HSV
ranges, whole UV islands and, since 2026-11-17, a greyscale `mask` image in the sheet's UV space
(`rule_mask`; its path expanded by `rule_mask_path`, `%USERPROFILE%` and `~` included) for paint that no
colour range separates from its neighbours (tool README, "Region rules"). Each rule's selection is opened
once against speckle; `"open": false` (2026-12-02) skips that, for thin painted trims and exact island masks,
which the opening erased under 3 texels wide.

Part of the `mmd-remix-pbr` skill ([SKILL.md](../../SKILL.md)); the full method and every option are in [tool/README.md](../../tool/README.md).

Run with the rpai venv's Python (`%USERPROFILE%\.rpai\venv\Scripts\python.exe`).

## Side effects

Reads a region rule's `mask` image when a rule names one (a missing mask stops the run); otherwise
rasterises classes in memory. Writes nothing.

## Exit codes

None: a library module, imported by `rpai` (`tool/rpai/cli.py`), not run on its own.
