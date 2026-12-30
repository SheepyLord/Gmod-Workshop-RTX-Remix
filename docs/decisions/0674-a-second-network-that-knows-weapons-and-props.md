# 0674. A second network that knows weapons and props

The user, 2026-12-30: "download available PBR and textures online for training. Most of our stuff will be on map, props and weapon
models", after [ADR 0673](0673-a-small-network-judges-pictures.md)'s first network. The rules of 0672 and 0673 stay: a null assignment is
better than a wrong one, and nothing is made glossy without evidence.

## The gap

The first network learned metal and roughness from tiling scans. On the sheets of guns, machines and furniture only a third of what it
took for metal was, so metal there needed a mask of the author's, which few add-ons have; and what it saw of their roughness was too
unsure to count.

## Decision

- **What it learned from** (besides 0673's scans and reviewed textures): SHEETS atlases of WORKS 3D models with their own roughness and
  metal (Objaverse, only CC-BY 4.0 and CC0; 5,600 of them weapons), 295 materials of MatSynth (only CC0 and CC-BY), 911 textures of
  add-ons that bring PBR maps of their own, and 16,000 more game textures from the Workshop for the pictures without an answer. An atlas's empty
  corners and masks that say nothing (white all over) do not count.
- **Licences decide what may be learned from.** A tenth of MatSynth is CC BY-NC-ND: an early training had it, was thrown away and
  repeated without it. `tools/surface_net/lessons.py` takes nothing whose licence is not on its list. The CC-BY works are named in
  [CREDITS.tsv](../../tools/surface_net/CREDITS.tsv); no texture of theirs is in this repository or in the package.
- **Teachers:** the first round's two (DINOv2 ViT-L/14), taught further for an hour with ten of their 24 blocks open. **Student:** RepVGG-A0 down to
  1/16 (weights MIT, from ImageNet), our own way back up; its three branches are folded into plain 3x3 convolutions, so that the converter's
  code runs it as fast as the first. The statistics of its layers are kept apart for scans and for game pictures.
- **Its twenty numbers come with it**, behind the weights in `rtx_surface_net.dat`: how names and picture are weighed (`weigh.py`), from
  where on it alone may find metal on a sheet, and how much of its roughness is taken (`fit_maps.py`: 733 materials that neither
  teacher nor student saw, a claim of shine that is not there counted twice). No module changes.

## Measured

MEASURED

## Not chosen

Training on whole Objaverse (its "BY-NC" and "BY-SA" parts would bind the package), an upscaler's normal and roughness models (0673).
