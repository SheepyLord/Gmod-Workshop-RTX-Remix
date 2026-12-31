# student.py

Trains the small network that ships, from materials with measured maps and from the teachers' judgement of the game
textures and of pieces of those materials. Prints measurements on the held-out pictures and materials, before the first
step if it goes on from a network, every minute at first and every five minutes later, and saves then and at the end.
They are taken with the statistics of game pictures, the only ones `export.py` keeps.

```text
python student.py <minutes> <out.pt> <blocks> <rate> [init.pt ...] [--soft FILE] [--pieces FILE --pieces-soft FILE]
                  [--together] [--width 48 48 96 192] [--weights FILE] [--seed 6] [the path options of lessons.py]
```

`<blocks>` is the number of blocks at the lowest level, `<rate>` the highest learning rate. A step takes 64 materials
with a family, 44 atlases, 28 add-on textures, 168 game pictures and, with `--pieces`, 100 pieces of materials.

Scans and atlases are normalised with statistics of their own, unless `--together` is given. That helps at first; but
`export.py` keeps only those of game pictures, so the last lesson needs `--together`: without it the shipped network
found 6 to 21 % of the metal on weapons where the same weights with the other statistics found 31 to 37 %.

In: the inputs of [`lessons.py`](lessons.py.md), `--soft` (`/content/soft.pt`, [`merge.py`](merge.py.md), made from the
same inputs: the pictures are matched by their order), `--pieces` and `--pieces-soft` ([`pieces.py`](pieces.py.md) and
the merged judgement of them), `--weights` (`/content/pre/a0.safetensors`: `model.safetensors`
of `timm/repvgg_a0.rvgg_in1k` on Hugging Face, MIT; with `--width 64 64 128 256`, a wider network, that of
`timm/repvgg_a1.rvgg_in1k`) and, if given, a network to go on from; of several, the
mean of their weights, which is of use only where one went on from the other.

Out: `<out.pt>` (`kind` 2). Side effects: the files `lessons.py` writes. Needs PyTorch and a graphics card (an A100),
NumPy and Pillow. The order of the batches depends on the three threads that read ahead, so two runs differ.

Exit codes: 0 done; 1 an error; 2 wrong arguments.
