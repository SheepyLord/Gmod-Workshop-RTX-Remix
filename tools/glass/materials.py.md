# materials.py

Writes the glass part's Remix mod (ADR 0550): `mod.usda` and `materials.usda`, one material for each tag texture
([`tags.py`](tags.py.md)) with the pictures of [`textures.py`](textures.py.md).

```powershell
python tools/glass/materials.py --out <mod folder>
```

`MATERIALS` is the table; helpers say what kind a material is:

- `glass()`: thick glass (`AperturePBR_Translucent`, `solid_glass`), index 1.517, green in depth, with the wave map. Thick
  glass has no roughness and ignores the game's draw colour: a tint is another material.
- `sheet(colour)`: one thin-walled sheet of glass: what a shard is drawn as from the moment it leaves its frame (tags `lying*`). `colour` is what one of them lets through.
  Closed bodies of thick glass that touch or overlap hold on to a ray, which takes the next shard's front for its way out and goes to and fro: a pile was black.
- `solid()`: opaque.
- `cut()`: opaque where the picture's alpha is over a half, nothing elsewhere: fully lit, casts shadows.
- `aglow()`, added to an opaque one: thin and rough, so that light on its back comes through. Edges, crumbs and crushed glass
  shine against the sun instead of standing black before it (the renderer's thin subsurface transmission; it reaches about a
  fifth of what the lit side throws back).
- `laid()`: blended and laid on what lies behind. Its tag must also stand in `rtx.decalTextures`
  (`packages/runtime/layers/classic_remix_defaults.conf`). On glass the renderer takes metallic 0.9 as a mirror facet.

**To rebuild the part's mod** after a change: `textures.py --out <mod>/textures`, `materials.py --out <mod>`, then
`python -E -s tools/inputs.py import glass --file <file>=mods/nlglass_rtx/<path>` for each changed file.

Writes only into `--out`. **Exit:** 0.
