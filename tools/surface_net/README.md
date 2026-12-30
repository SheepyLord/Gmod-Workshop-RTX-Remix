# tools/surface_net

Trains the small network that says what a game texture is made of
([ADR 0673](../../docs/decisions/0673-a-small-network-judges-pictures.md)).

## Order

1. [`scans.py`](scans.py.md): fetch the material scans, CC0 ones (about 13 minutes) and those of MatSynth.
2. [`objects.py`](objects.py.md): fetch texture atlases of 3D models.
3. [`lessons.py`](lessons.py.md): puts these and the game pictures together; run it once to count them.
4. [`teach.py`](teach.py.md): teach two teachers further, one on each card (an hour each), and let them judge the
   game pictures.
5. [`merge.py`](merge.py.md): one judgement out of the two.
6. [`student.py`](student.py.md): train the small network (105 minutes); two were trained, one on each card.
7. [`export.py`](export.py.md): write `rtx_surface_net.dat`.
8. [`judge.py`](judge.py.md): export and see what the exported network says of the reviewed textures.
9. [`weigh.py`](weigh.py.md): fit how much the picture counts against the names.
10. [`fit_maps.py`](fit_maps.py.md): fit from where on its metal counts and how much of its roughness is taken.

[`weighing.py`](weighing.py.md) holds the numbers of steps 9 and 10 in the network's file.
[`common.py`](common.py.md) holds what the steps share. Keep the scripts together in one folder.

The training steps run on a rented machine with two A100 or on Google Colab and never need the game. Their default
paths are under `/content`, and `/dev/shm/pbr` for the materials of MatSynth and of the models. They need PyTorch,
NumPy, Pillow and requests, and MatSynth pyarrow and fsspec. `PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True` was
set for the training steps.

## The teachers

The teachers of the last training went through two lessons, the second going on from the first:

1. The first round's `teach.py`, 20 minutes, from DINOv2 as published. It is not in this folder any more; it is in git
   at commit `a8d0c59c`, with its `common.py`: `teach.py 20 teacherA.pt`, the second with
   `--model dinov2_vitl14_reg --seed 11`.
2. `teach.py 62 teacherA.pt teacher4A.pt --blocks 10 --batch-scans 12 --batch-objects 16 --batch-pictures 28 --seed 31`,
   the second with `--seed 32`.

One card for each teacher (`CUDA_VISIBLE_DEVICES=0` and `1`), each with its own `--soft`. The two students were
`student.py 105 studentA.pt 13 0.004 --seed 6` and `student.py 105 studentB.pt 8 0.004 --seed 7`.

## The picture archives

Zip files, each with `index.json` and pictures. The index maps a number to:

- reviewed textures (`corpus256.zip`, `<number>.jpg` of 256x256): `{cls, map, held, mat, tex, prop, shader, world, see,
  w, h}`. `held` is true for pictures of the maps kept out of training; hold out whole maps.
- stock textures (`stock256.zip`, `<number>.jpg` of 256x256): `{tex, mat, cls, frm, prop, bump, world, w, h}`.
- Workshop textures (`ws256.zip`, `<number>.jpg` of 256x256): `{kind, cls, frm, world, w, h}`; `kind` is `map`,
  `prop`, `weapon` or `vehicle`.
- add-ons' own PBR maps (`wspbr.zip`, 512x512): `{kind, fmt, nor}`, with `<number>_c.jpg` (colour), `<number>_n.jpg`
  (the normal's x and y, roughness in blue) and `<number>_m.jpg` (metal).

The pictures are not in this repository because they are game content.

## Licences

- ambientCG and Poly Haven scans: CC0.
- MatSynth: not all of it may be used. About a tenth of the dataset (source `deschaintre_2020`) is CC BY-NC-ND 2.0, and
  nothing may be made from that. Only materials whose licence is exactly `CC0` or `CC-BY` are taken: `scans.py matsynth`
  leaves the others out, and `lessons.py` refuses them in a list that still holds them. Licence and authors of every
  material taken are kept in `ms.json`.
- Objaverse: `objects.py` takes only models whose licence is CC-BY 4.0 or CC0, and keeps licence, author and title of
  every one in `ob.json`. `lessons.py` refuses any entry whose licence is not `cc0` or `by`.
- DINOv2: Apache-2.0.
- RepVGG-A0 weights (timm): MIT.

CC-BY asks for credit: [`credits.py`](credits.py.md) writes [`CREDITS.tsv`](CREDITS.tsv) from `ms.json` and `ob.json`.
