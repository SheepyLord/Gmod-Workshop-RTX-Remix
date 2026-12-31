# tools/surface_net

Trains the small network that says what a game texture is made of
([ADR 0673](../../docs/decisions/0673-a-small-network-judges-pictures.md)).

## Order

1. [`scans.py`](scans.py.md): fetch the material scans, CC0 ones (about 13 minutes) and those of MatSynth.
2. [`objects.py`](objects.py.md): fetch texture atlases of 3D models.
3. [`lessons.py`](lessons.py.md): puts these and the game pictures together; run it once to count them.
4. [`teach.py`](teach.py.md): teach the teachers further (about an hour each) and let them judge the game pictures.
5. [`pieces.py`](pieces.py.md): cut pieces of the materials and let the teachers judge those too.
6. [`merge.py`](merge.py.md): one judgement out of all teachers'.
7. [`student.py`](student.py.md): train the small network (two hours).
8. [`export.py`](export.py.md): write `rtx_surface_net.dat`.
9. [`judge.py`](judge.py.md): export and see what the exported network says of the reviewed textures.
10. [`weigh.py`](weigh.py.md): fit how much the picture counts against the names.
11. [`fit_maps.py`](fit_maps.py.md): fit from where on its metal counts and how much of its roughness is taken.

[`weighing.py`](weighing.py.md) holds the numbers of steps 10 and 11 in the network's file.
[`common.py`](common.py.md) holds what the steps share. Keep the scripts together in one folder.

The training steps run on a rented machine with two A100 or on Google Colab and never need the game. Their default
paths are under `/content`, and `/dev/shm/pbr` for the materials of MatSynth and of the models. They need PyTorch,
NumPy, Pillow and requests, and MatSynth pyarrow and fsspec. `PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True` was
set for the training steps.

## How the shipped network was trained

The teachers went through three lessons, each going on from the one before. The first two still left out works by
their licence, rating and name
([ADR 0674](../../docs/decisions/0674-a-second-network-that-knows-weapons-and-props.md)); the third took everything:

1. The first round's `teach.py`, 20 minutes, from DINOv2 as published. It is not in this folder any more; it is in git
   at commit `a8d0c59c`, with its `common.py`: `teach.py 20 teacherA.pt`, the second with
   `--model dinov2_vitl14_reg --seed 11`.
2. `teach.py 62 teacherA.pt teacher4A.pt --blocks 10 --batch-scans 12 --batch-objects 16 --batch-pictures 28 --seed 31`,
   the second with `--seed 32`.

3. The same options, each with its own `--soft`: `teach.py 45 teacher4B.pt teacher5B.pt --seed 42`, and for the other
   `teach.py 36 teacher4A.pt teacher5a.pt --seed 41` while the last atlases were still being fetched, then
   `teach.py 24 teacher5a.pt teacher5A.pt --seed 43` with all of them.

The student too, each time from the one before:

1. `student.py 105 student4A.pt 13 0.004 --seed 6`, taught by `teacher4A` and `teacher4B`.
2. `student.py 105 student5.pt 13 0.003 student4A.pt --seed 8`, on everything, taught by `teacher5A` and `teacher5B`.
3. `pieces.py cut pieces.pt --each 1 2 3 6`, judged by `teacher4A` and `teacher5B` (as good together as all four), the
   game pictures by `teacher4A`, `teacher5A` and `teacher5B`; then `student.py 120 student6.pt 13 0.002 student4A.pt
   student5.pt --together --pieces pieces.pt --pieces-soft pall.pt --seed 11`.

The numbers in its file were fitted on 1,121 held-out materials: those `fit_maps.py gather` had kept for this network, and with them those it had
kept for the version before, without the ones that are the same. What is held out goes by the name, so neither version learned from any of them.

## The picture archives

Zip files, each with `index.json` and pictures. The index maps a number to:

- reviewed textures (`corpus256.zip`, `<number>.jpg` of 256x256): `{cls, map, held, mat, tex, prop, shader, world, see,
  w, h}`. `held` is true for pictures of the maps kept out of training; hold out whole maps.
- stock textures (`stock256.zip`, `<number>.jpg` of 256x256): `{tex, mat, cls, frm, prop, bump, world, w, h}`.
- Workshop textures (`ws256.zip`, `<number>.jpg` of 256x256): `{kind, cls, frm, world, w, h}`; `kind` is `map`,
  `prop`, `weapon`, `vehicle` or `character`.
- add-ons' own PBR maps (`wspbr.zip`, 512x512): `{kind, fmt, nor, held}`, with `<number>_c.jpg` (colour), `<number>_n.jpg`
  (the normal's x and y, roughness in blue) and `<number>_m.jpg` (metal).

The pictures are not in this repository because they are game content.

## Sources

- ambientCG and Poly Haven scans: CC0.
- MatSynth: CC0, CC-BY, and about a tenth CC BY-NC-ND 2.0 (source `deschaintre_2020`).
- Objaverse 1.0: each model under the licence its author chose.
- DINOv2: Apache-2.0.
- RepVGG-A0 weights (timm): MIT.

`ms.json` and `ob.json` keep licence, authors and source of every work taken.
