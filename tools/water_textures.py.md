# water_textures.py

Makes the pictures of RTX Water's white water (`cl_white.lua`, `cl_mist.lua`, `cl_prints.lua` of the add-on) and the small tag
textures that lead the renderer to their materials. Everything is drawn from formulas, with fixed seeds: the same version of
the libraries gives the same bytes again, and nothing is taken from anywhere else.

```powershell
python tools\water_textures.py --out out\water-textures                 # everything, about half a minute
python tools\water_textures.py --out out\water-textures --only wet      # one of them: spray, air or wet
```

| File | What it shows |
|---|---|
| `textures/spray_a.dds`, `spray_n.dds` | four clumps of torn water in eight moments each, from a net of strings full of fine drops to drops alone. The sheet tears as water does: holes grow at a steady speed, strings are left between them, which neck and break into drops. In the later moments the drops are drawn smaller, because the cards they are on have grown |
| `textures/air_a.dds`, `air_n.dds` | clusters of air bubbles, dense to few |
| `textures/wet_a.dds` | wet marks on the ground: a left and a right sole, a spot, a puddle |
| `materials/rtx_water/w_spray.vtf`, `w_air.vtf`, `w_wet.vtf` | their tags: 16 x 16 pixels nobody sees, whose hash is the name of a material in the mod's `materials.usda` |
| `materials/rtx_water/w_mist.vtf` | four soft clouds, drawn as they are |

Colour is BC3, normals BC5 (octahedral, half the size). Each smaller picture of a cut-out covers the same share of its pixels as the
first (the alpha test is at 110 of 255, as in the materials), so that fine strings do not vanish with distance. The colours have next
to no tint: light passes many layers of spray, and each would add its own.

Prints the hash and the CRC-32 of each tag as JSON: both stand in `cl_data.lua` and have to be written there when a tag changes
([`test_remix_tag_textures.py`](tests/test_remix_tag_textures.py.md) compares them). Take new files into the package with
`tools\inputs.py import fixes --file <file>=<its place>`.

Needs numpy, scipy, Pillow and xxhash. Writes only into `--out`. Exit code 0, or 2 for wrong arguments.
