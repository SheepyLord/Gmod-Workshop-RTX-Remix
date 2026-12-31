# pieces.py

Lets the teachers judge pieces of the training materials themselves, so that [`student.py`](student.py.md) learns from
their judgement and not from the measured maps alone. The maps say what a material is, not what its colours give away:
on the sheets of weapons the teachers found twice as much metal as a student that had learned from the maps only.

```text
python pieces.py cut <pieces.pt> [--each 2 2 4 6] [--seed 9] [the path options of lessons.py]
python pieces.py judge <teacher.pt> <pieces.pt> <out.pt> [--games FILE] [the path options of lessons.py]
```

- `cut` turns, scales and cuts every material that is not held out and makes it look like a game texture, as
  `student.py` does. `--each`: pieces of every scan, prop, weapon and add-on's texture.
- `judge` writes what one teacher says of the pieces and, with `--games`, what it says of the game pictures, as they are
  and mirrored, like [`teach.py`](teach.py.md) does for the teacher it taught.

[`merge.py`](merge.py.md) makes one judgement out of several teachers'.

In: the inputs of [`lessons.py`](lessons.py.md) and teachers saved by `teach.py`. Out: the files named, 200 KiB a piece
and 40 KiB a judgement of one. Side effects: DINOv2's code and weights are downloaded through torch.hub; the files
`lessons.py` writes. Needs PyTorch and a graphics card (an A100), NumPy and Pillow, and as much memory as the pieces
take.

Exit codes: 0 done; 1 an error; 2 wrong arguments.
