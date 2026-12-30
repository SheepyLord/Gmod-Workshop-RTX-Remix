# 0673. A small network judges what names do not say

The user, 2026-12-30: "I like the idea of using some model to predict. Ideally the smoothness, metallicity etc... maps should be
looking good, avoid incorrect assignment, a null assignment is better than incorrect assignment, avoid making everything look
glossy", and to train on rented graphics cards rather than on their PC. Belongs to [ADR 0672](0672-surface-pbr-from-names-and-pictures.md).

## The gap

Checked against the project's reviewed remasters (8,900 textures), the names alone name the substance right for 54 % of map
textures and nearly right for 8 %, say nothing for 28 % and are wrong for 10 %.

## Decision

- **Training data:** 3,400 CC0 material scans (ambientCG, Poly Haven) with measured roughness, metal and relief, made to look like game
  textures (light painted in, block compression, colour shifts, sheets of several substances); the reviewed textures, of which five
  whole maps are held out; the stock textures of the game where the name is plain. Pictures and scans stay out of this repository.
- **Teachers and student:** two large vision models (DINOv2 ViT-L/14, Apache-2.0) with their last blocks trained on that and their
  judgements averaged, then a small plain convolutional network (2.06 million weights) that learns from the scans and from that judgement of
  14,500 game textures. Trained alone, the small one named 35 % of the held-out textures right; the teachers 64 % (88 % of those they are sure of), the student 56 %.
- **It sees** a texture at 256 x 256 and says for each spot of a 128 x 128 grid how likely each of 18 families is, how metallic and
  rough it is and how sure it is; the statistics of its layers are those of game textures, not of scans.
- **It never decides alone.** `Decide()` in `surface_net.cpp` weighs it against the names by how often each kind of name was
  right; `tools/surface_net/weigh.py` fits how much it counts, with a wrong claim twice as dear as a right one is worth, and a wrong claim of
  metal, tile or marble six times. Without a name it needs 59 % (metal, tile and marble 85 %) to be believed. Where it contradicts a weak word and
  is very sure, its own claim takes the word's place; a strong word it can only silence.
- **It may not switch metal on by itself** on sheets of many substances: guns, machines, vehicles. Compared with the masks that some weapon add-ons
  bring, only a third of what the first network took for metal was, mostly dark plastic was not. There the author's mask decides, and the picture can only take away. A later network whose numbers allow it may find metal
  by itself, on weapons and gear alone and only where the colour is bright: a metal's colour is its reflectance, so nothing dark is bare metal.
- **It moves the level of the roughness, not its grain.** It sees spots of a texture, not its fine pattern: where it is sure, the roughness
  around a texel goes some of the way to what it saw, and the pattern that the recipe reads from the colour stays on top. On 733 materials with
  their own maps that is as right as taking its values as they are (the same error to three digits), and keeps twice the fine pattern.
- **Its numbers go with it.** How names and picture are weighed, from where on its roughness and metal count: twenty-one numbers that belong to
  one network. The converter has the first one's; a later network brings its own at the end of its weights' file, so that a better one
  needs no new module.
- **It runs on the processor**, on the converter's threads, in our own code (AVX2 or SSE, no library): 17 ms a texture on one thread of a Ryzen 9 9950X3D, 23 to 35 beside other work. The weights
  are 8-bit numbers in `data_static/rtx_surface_net.dat` (checked by length and CRC); without the file the names decide alone.
- The scripts are in `tools/surface_net/`; retraining needs the reviewed remasters, which only the maintainer has.

## Not chosen

ONNX Runtime or DirectML (15 to 200 MB more to ship, a driver to depend on); running the vision model itself in the game (350 MB);
an upscaler's published normal and roughness models (they take brightness for smoothness: correlation 0.95, everything bright shines).

## Measured

Names alone, and weighed with the picture, against the reviewed textures (`weigh.py`):

| | right | alike | nothing said | wrong | wrongly shiny |
|---|---|---|---|---|---|
| five maps it never saw, names | 63.2 % | 8.9 % | 21.0 % | 6.2 % | 0.7 % |
| the same, with the picture | 62.6 % | 9.0 % | 22.3 % | 5.8 % | 0.3 % |
| maps it learned from, names | 36.4 % | 8.6 % | 48.0 % | 6.3 % | 0.6 % |
| the same, with the picture | 51.3 % | 8.9 % | 36.8 % | 2.7 % | 0.4 % |

Some of what counts as wrong is not: the review calls a wooden cabinet "plastic" where its author painted laminate.

## Next

A second network learns from the atlases of freely licensed 3D models and from the masks of add-ons, so that it knows metal on weapons and props.
