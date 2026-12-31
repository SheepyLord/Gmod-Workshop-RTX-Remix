# merge.py

Averages the judgements of several teachers ([`teach.py`](teach.py.md) with other models or seeds,
[`pieces.py`](pieces.py.md)) into the one the student learns from. Teachers that agree are right more often than each of
them; where they differ about roughness the result is less sure.

```
python merge.py softA.pt softB.pt ... --out soft.pt
```

Reads files of the same pictures and writes `--out`. For the game pictures it prints how often each and all together
name the held-out ones right. Needs PyTorch. Exit code 0; 1 or a Python error if something is wrong; 2 wrong arguments.
