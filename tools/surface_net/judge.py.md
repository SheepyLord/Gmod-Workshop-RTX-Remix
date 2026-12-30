# judge.py

Exports the network (either layout) with [`export.py`](export.py.md) and writes what the exported
one, with its 8-bit weights, says of every reviewed texture.

```text
python judge.py <student.pt> [--net-file FILE] [--reviewed ZIP] [--out FILE]
```

In: the network and the reviewed archive. Out: `--net-file` (`/content/rtx_surface_net.dat`) and `--out`
(`/content/pred.npz`): `keys`, `P` (family probabilities), `M` (share of metal spots), `R` (mean roughness).

Exit codes: 0 done; 1 an error; 2 wrong arguments.
