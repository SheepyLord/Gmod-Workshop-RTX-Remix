# student.py

Trains the small network that ships, from materials with measured maps and from the teachers' judgement of the game
textures. Prints measurements on the held-out pictures and materials, every minute at first and every five minutes
later, and saves then and at the end.

```text
python student.py <minutes> <out.pt> <blocks> <rate> [init.pt] [--soft FILE] [--weights FILE] [--seed 6]
                  [the path options of lessons.py]
```

`<blocks>` is the number of blocks at the lowest level, `<rate>` the highest learning rate. A step takes 64 materials
with a family, 44 atlases, 28 add-on textures and 168 game pictures.

In: the inputs of [`lessons.py`](lessons.py.md), `--soft` (`/content/soft.pt`, [`merge.py`](merge.py.md), made from the
same inputs: the pictures are matched by their order), `--weights` (`/content/pre/a0.safetensors`: `model.safetensors`
of `timm/repvgg_a0.rvgg_in1k` on Hugging Face, MIT) and, if given, a network to go on from.

Out: `<out.pt>` (`kind` 2). Side effects: the files `lessons.py` writes. Needs PyTorch and a graphics card (an A100),
NumPy and Pillow. The order of the batches depends on the three threads that read ahead, so two runs differ.

Exit codes: 0 done; 1 an error; 2 wrong arguments.
