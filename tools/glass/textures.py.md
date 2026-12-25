# textures.py

Draws every texture of the glass part's Remix mod and encodes it. All of it is computed here from fixed seeds: no
photograph, no download, MIT like the add-on.

```powershell
python tools/glass/textures.py --out <folder>                      # <picture>.<channel>.rtex.dds
python tools/glass/textures.py --out <folder> --only crack edge --png   # some, with the pictures to look at
```

| Picture | Size | What |
|---|---|---|
| `wave.n` | 256², 16 bits a channel, repeats every 64 units | the slow waviness of window glass, 0.3 degrees at most: 8 bits cannot hold it |
| `crack.a` `.n` | 2048 x 1024 | one sheet for all that is laid on a cracked pane, so a pane's cracks are one draw: eight rows of crack (64 units long, 1.5 wide: a hairline, and to one side of it the crack's own face with fine lines across; a few shells) and, between the upper and the lower four, four stars (18 units wide) |
| `crush.a` `.n` | 512² | four hearts of an impact, white grains; the upper two with a bullet's hole |
| `craze.a` `.n` | 1024², repeats every 24 units | tempered glass that has let go and still stands: clear dice, about four tenths of a unit, that still lie face to face (the sheet mirrors, a little shaken), in a net of white cracks: a few long ones, branches between them, the fine ones round each die |
| `pile.a` `.n` `.m` | 3072 x 1024 | what lies on a floor, seen from above, cut out piece by piece, no outline round; three side by side: a heap of dice (34 units), a bed of splinters (48), dice that ran out from the left to the right (44) |
| `edge.a` `.n` `.r` | 1024 x 128 | broken glass from its side, 16 units a repeat. Upper half: the wall, a smooth mirror, curved ribs, hackle, light and dark by stretches. Lower half: the flakes a face has lost along the edge, shells with ripples, in groups, cut out |
| `crumb.a` `.m` `.r` | 64² | the looks of a crumb in four strips, each with its sides below its top: white, green in its depth, a mirror, glitter (a mirror a little blind, so that one in thirty throws a lamp at whoever looks) |
| `wire.a` | 256² | the net inside wired glass |
| `frost.a` | 512² | etched glass: a white veil of fine grain |
| `rain.n` | 8 x 8 pictures of 256² | rain on a window, 16 units a repeat: beads that stand, drops that run by fits and starts and leave a string of beads; 12 pictures a second, five and a third seconds that begin again. Takes a minute or two to draw |
| `mirror.a` | 8² | one colour: a material without a picture would take the tag's dark noise for its own |

`.a` is colour and alpha (BC7), `.n` a normal map as Remix's octahedral pair (BC5; `wave.n` R16G16), `.r` roughness, `.m` metalness (BC4).

**Needs** numpy, Pillow, scipy and the NVTT exporter that the RTX Remix Toolkit installs (`RPAI_REMIX_TOOLKIT`: another
folder). Writes only into `--out`. **Exit:** 0; a failed encoder raises.
