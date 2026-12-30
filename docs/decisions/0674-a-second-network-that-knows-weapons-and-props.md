# 0674. A second network that knows weapons and props

The user, 2026-12-30: "download available PBR and textures online for training. Most of our stuff will be on map, props and weapon
models", after [ADR 0673](0673-a-small-network-judges-pictures.md)'s first network. The rules of 0672 and 0673 stay: a null assignment is
better than a wrong one, and nothing is made glossy without evidence.

## The gap

The first network learned metal and roughness from tiling scans. On the sheets of guns, machines and furniture only a third of what it
took for metal was, so metal there needed a mask of the author's, which few add-ons have; and what it saw of their roughness was too
unsure to count.

## Decision

- **What it learned from** (besides 0673's scans and reviewed textures): 14,175 atlases of 11,201 3D models with their own roughness and
  metal (Objaverse, only CC-BY 4.0 and CC0; 5,600 of them weapons), 295 materials of MatSynth (only CC0 and CC-BY), 911 textures of
  add-ons that bring PBR maps of their own, and 16,000 more game textures from the Workshop for the pictures without an answer. An atlas's
  empty corners and masks that say nothing (white all over) do not count.
- **From the two collections downloaded for it, Objaverse and MatSynth, only CC0 and CC-BY works.** This was the agent's own precaution, not
  asked for: whether the licence of a picture reaches a network that learned from it is not settled. It says nothing about the other sources
  above. Nearly half of the MatSynth materials first taken (271 of 566) are CC BY-NC-ND; 68 minutes of training with them were thrown away and
  repeated without them, with no measurable difference. Models that Objaverse marks as age restricted were left out too, also unasked.
  `tools/surface_net/lessons.py` takes nothing whose licence is not on its list. The CC-BY works are named in [CREDITS.tsv](../../tools/surface_net/CREDITS.tsv); no texture of theirs is in this repository or in
  the package.
- **Teachers:** the first round's two (DINOv2 ViT-L/14), taught further for an hour with ten of their 24 blocks open. **Student:** RepVGG-A0
  down to 1/16 (weights MIT, from ImageNet), our own way back up; its three branches are folded into plain 3x3 convolutions, so that the
  converter's code runs it as fast as the first. The statistics of its layers are kept apart for scans and for game pictures.
- **Its twenty-one numbers come with it**, behind the weights in `rtx_surface_net.dat`: how names and picture are weighed (`weigh.py`), and what
  of its metal and roughness is taken (`fit_maps.py`, on 733 materials that neither teacher nor student saw; a shine that is not there counts
  three times). No module changes.
- **Metal by itself on weapons and gear only, and only where the colour is bright.** Dark steel and black plastic look alike in a picture,
  and its claims on dark texels were mostly wrong; a metal's colour is its reflectance, so bright claims are the ones that can be true. The
  numbers are chosen so that at least four of five claims are right on weapons and add-ons. Everything else keeps the names' and the
  author's word.

## Measured

Names alone, and weighed with the picture, against the reviewed textures (`weigh.py`):

| | right | alike | nothing said | wrong | wrongly shiny |
|---|---|---|---|---|---|
| five maps no network saw, names | 63.2 % | 8.9 % | 21.0 % | 6.2 % | 0.7 % |
| the same, first network | 62.6 % | 9.0 % | 22.3 % | 5.8 % | 0.3 % |
| the same, second network | 63.2 % | 8.6 % | 22.5 % | 5.4 % | 0.2 % |
| maps it learned from, first network | 51.3 % | 8.9 % | 36.8 % | 2.7 % | 0.4 % |
| the same, second network | 53.9 % | 9.0 % | 35.3 % | 1.6 % | 0.2 % |

The converter's roughness and metal against the materials' own maps, 733 materials that no network saw (weapons, props and add-ons as gear); too
shiny: the share of the area that is smoother than its author's by more than 0.2:

| | scans | props | weapons | add-ons |
|---|---|---|---|---|
| roughness error, first network | 0.168 | 0.205 | 0.195 | 0.211 |
| roughness error, second network | 0.163 | 0.200 | 0.191 | 0.163 |
| too shiny, first network | 11 % | 27 % | 17 % | 25 % |
| too shiny, second network | 8 % | 23 % | 15 % | 12 % |
| mean roughness, first, second, their authors' | 0.66, 0.67, 0.60 | 0.50, 0.53, 0.53 | 0.50, 0.52, 0.46 | 0.51, 0.58, 0.54 |
| metal: claims that are right, first network | 75 % | none claimed | none claimed | none claimed |
| metal: claims that are right, second network | 91 % | 58 % | 82 % | 84 % |
| metal found, second network | 48 % | 23 % | 25 % | 16 % |

On 76 textures of add-ons, seen whole, 95 % of the area it calls metal is metal. The file has 5.9 MB instead of 2.1 MB, 4.9 in
the package. Two whole maps are converted in 1.25 and 2.45 s (first network 1.34 and 2.77 s). The process needs 66 MiB more memory for that time
(260 instead of 194 MiB at the most) and 8 MiB instead of 5 afterwards.

## Not chosen

The "BY-NC" and "BY-SA" parts of Objaverse (the same precaution); an upscaler's normal and roughness models (0673);
taking its metal on props, where half of even the bright claims were wrong; a second student with 8 instead of 13 deep blocks (4.0 MB): as good on
maps and roughness, but a fifth of the metal it found on add-ons' textures was none.
