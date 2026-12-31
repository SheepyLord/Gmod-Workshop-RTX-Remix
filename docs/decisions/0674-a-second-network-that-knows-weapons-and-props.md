# 0674. A second network that knows weapons and props

The user, 2026-12-30: "download available PBR and textures online for training. Most of our stuff will be on map, props and weapon
models", after [ADR 0673](0673-a-small-network-judges-pictures.md)'s first network; and on its first version: "Fixed your trained model, no
more self-imposed restriction" and "Figure out a solution if metal still lags". The rules of 0672 and 0673 stay: a null assignment is
better than a wrong one, and nothing is made glossy without evidence.

## The gap

The first network learned metal and roughness from tiling scans. On the sheets of guns, machines and furniture only a third of what it
took for metal was, so metal there needed a mask of the author's, which few add-ons have; and what it saw of their roughness was too
unsure to count.

## Decision

- **What it learned from.** 3,400 scans of ambientCG and Poly Haven, 4,568 materials of MatSynth, 26,425 atlases of 3D models with their own
  roughness and metal (34,333 models of Objaverse looked at, every category; 8,481 atlases of weapons), 1,012 textures of add-ons that bring PBR
  maps of their own, and 35,244 game textures: the reviewed ones, the games' own and those of the Workshop items on this disk. An atlas's empty
  corners and masks that say nothing (white all over) do not count.
- **Nothing is left out by its licence, its rating or its name.** The first version of this network had three such filters, all the agent's own
  idea: only CC0 and CC-BY from Objaverse and MatSynth; no model that Objaverse marks as age restricted; and no Workshop texture whose path holds
  a word like "skin", "body", "face", "cloth" or "nude". What they had done: the first left out 5,911 of 77,156 usable models in the ten
  categories looked at then, and nearly half of what had been fetched of MatSynth; the second nothing, since not one of 266,248 usable models has
  the mark; the third 6,349 textures, characters above all, but also guns and their skins. Teachers and student were trained on without them.
- **What still decides:** models are looked at in order of their likes, up to a number for each category, because of the time it takes; a material
  must have a colour and a roughness of at least 256 pixels that are not one flat value, and must not be see-through; of the Workshop, normal
  maps, sprites, decals and the like are no surfaces. Materials that MatSynth took from ambientCG and Poly Haven are here already. One in ten
  scans, one in forty atlases, one in twelve add-on textures and five whole maps are kept out to test with.
- **Teachers:** the first round's two (DINOv2 ViT-L/14), taught further with ten of their 24 blocks open: an hour each on the filtered pictures, then
  60 and 45 minutes on all of them.
- **Student:** RepVGG-A0 down to 1/16 (weights MIT, from ImageNet), our own way back up; its three branches are folded into plain 3x3 convolutions,
  so that the converter's code runs it as fast as the first. Three lessons: 105 minutes on the filtered pictures, 105 on all, and 120 that go on
  from the mean of those two.
- **The third lesson is about metal.** After the second the small network knew more names but claimed metal on weapons worse than before: at four
  right claims in five it found 6 % of it, where two teachers together find 57 %. Two reasons, two cures. *Statistics:* the layers' statistics
  were kept apart for materials and for game pictures, and only the latter ship; with the others the same weights found 31 %. Now all pictures
  share the ones that ship. *Lesson:* a measured map says what a material is, not what its colours give away. 72,378 pieces of the materials, made
  to look like game textures, were judged by two of the teachers, and the student learns that judgement of the very picture it sees, beside the
  measured maps. Now it finds 49 %, and over the whole curve of right against found it knows metal on weapons as well as its teachers do
  ([RESEARCH](../RESEARCH.md#the-second-network-adr-0674-2026-12-31)).
- **Its twenty-one numbers come with it**, behind the weights in `rtx_surface_net.dat`: how names and picture are weighed (`weigh.py`), and what
  of its metal and roughness is taken (`fit_maps.py`, on 1,121 materials that it never saw; a shine that is not there counts three times).
- **Metal by itself on weapons and gear only, and only where the colour is bright.** Dark steel and black plastic look alike in a picture, and
  what is dark throws little light back whatever it is made of: a lower limit would find 3 % more of the light that metal throws back, and spoil
  more sheets. The numbers are chosen so that at least four of five claims are right on weapons and on add-ons' textures. Everything else keeps
  the names' and the author's word.
- **Two rules of the converter change for weapons and gear**, the only change to the module:
  - *Gold, brass and copper count.* "Bare metal is grey" ([0672](0672-surface-pbr-from-names-and-pictures.md)) threw away whatever the network
    called metal on a coloured spot. Those claims are as right as the grey ones (81 % on weapons, 93 % on add-ons' textures), and they were a
    quarter of the visible metal it had found on weapons and half of it on add-ons' textures. On metal that repeats, a coloured spot is rust, and
    such claims are wrong (4 to 23 % right): there the rule stays.
  - *A weapon's folder is enough.* The converter is 63 % sure of what a folder says, and took the rest off metal and shine although the network
    says of each spot how sure it is: metal never got above 0.57. A weapon's folder counts 88 % now, the number everything here is fitted and
    measured with. The relief stays as strong as it was with 63 %.

## Measured

Names alone, and weighed with the picture, against the reviewed textures (`weigh.py`):

| | right | alike | nothing said | wrong | wrongly shiny |
|---|---|---|---|---|---|
| five maps no network saw, names | 63.2 % | 8.9 % | 21.0 % | 6.2 % | 0.7 % |
| the same, first network | 62.6 % | 9.0 % | 22.3 % | 5.8 % | 0.3 % |
| the same, this network | 64.8 % | 9.5 % | 19.6 % | 5.9 % | 0.2 % |
| maps it learned from, first network | 51.3 % | 8.9 % | 36.8 % | 2.7 % | 0.4 % |
| the same, this network | 57.0 % | 8.9 % | 32.9 % | 1.0 % | 0.2 % |

The converter's roughness and metal against the materials' own maps, 1,121 materials that this network never saw; weapons and add-ons' textures as
the game does them, with the rules of each version. Too shiny: the share of the area that is smoother than its author's by more than 0.2:

| | scans | props | weapons | add-ons |
|---|---|---|---|---|
| roughness error, first network | 0.187 | 0.206 | 0.208 | 0.210 |
| roughness error, now | 0.155 | 0.190 | 0.177 | 0.159 |
| too shiny, first network | 13 % | 27 % | 14 % | 21 % |
| too shiny, now | 6 % | 20 % | 14 % | 14 % |
| mean roughness: first, now, their authors' | 0.64, 0.66, 0.59 | 0.50, 0.55, 0.53 | 0.54, 0.50, 0.46 | 0.55, 0.56, 0.54 |
| metal, first network: claims that are right, metal found | 86 %, 32 % | none claimed | none claimed | none claimed |
| metal, now: claims that are right, metal found | 90 %, 63 % | none claimed | 81 %, 41 % | 96 %, 23 % |
| the same by the light it throws back | 95 %, 69 % | | 81 %, 64 % | 95 %, 47 % |

What the new lessons alone brought, against the version with the three filters and with the rules it had: metal found on weapons 35 instead of 23 %,
at 80 % right both times; roughness error on weapons 0.177 instead of 0.191, on scans 0.155 instead of 0.175; names right on unseen maps 64.8 instead of
63.2 %.

**In the game** (public build, 1080p, this branch laid over the last package): on gm_mall 123 surfaces, the 109 that the map lists ready 1.3 s after it
begins to load, 5.7 s of processor time; the first network took 1.4 and 6 s. Weapons with plain copies of the game's own sheets, which no hand-made
material covers: the sheet of the steel revolver is 0.25 metal on the mean, a golden copy of it 0.32, the black SMG's and the painted crowbar's 0.00; the
gold reads as gold instead of yellow paint. gm_construct and gm_mall look as before. Four starts, the last with these files; no script error, no crash.

The file has 5.9 MB instead of 2.1, 4.9 in the package. The version with the filters, which has the same size, needed 66 MiB more memory than the first
network while it works (260 instead of 194 MiB at the most) and 8 MiB instead of 5 afterwards.

**Not run with it:** the x86-64 and dev branches, a server, an 8 GB card.

## Not chosen

- A wider small network (RepVGG-A1's widths, 10.4 MB, 7 instead of 4 ms a texture on ten threads). The converter reads its file and it was ready to
  learn, but the narrow one already knows metal as well as its teachers.
- Metal by spots on other props: 62 % of the claims would be right.
- Eight looks at a sheet, votes of spots of one colour, a rule fitted over all the network says: no more metal found, or hardly.
- A student with 8 instead of 13 deep blocks (4.0 MB): as good on maps and roughness, but a fifth of the metal it found on add-ons' textures was none.
- An upscaler's normal and roughness models (0673).
