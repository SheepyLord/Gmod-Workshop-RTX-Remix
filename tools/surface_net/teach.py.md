# teach.py

Teaches a teacher further: DINOv2 (ViT-L/14) with small heads, its last blocks and heads trained on all of
[`lessons.py`](lessons.py.md). Then it judges every game picture, as it is and mirrored. Held-out pictures and
materials are kept out of training and measured, before the first step, every four minutes and at the end.

```text
python teach.py <minutes> <start.pt> <out.pt> [--soft FILE] [--blocks 8] [--batch-scans 16] [--batch-objects 14]
                [--batch-addons 10] [--batch-pictures 44] [--seed 5] [the path options of lessons.py]
```

`<start.pt>` is a teacher saved by this script or by the first round's ([README](README.md#the-teachers)). Two
teachers with other models and seeds are averaged by [`merge.py`](merge.py.md).

In: the start teacher and the inputs of `lessons.py`. Out: `<out.pt>`, the teacher, and `--soft` (`/content/soft.pt`),
its judgement of all game pictures. Side effects: DINOv2's code and weights are downloaded through torch.hub; the files
`lessons.py` writes. Needs PyTorch and a graphics card (an A100), NumPy and Pillow.

Exit codes: 0 done; 1 an error; 2 wrong arguments.
