# weigh.py

Fits how much the picture says against the names: the struct `Weighing` in the converter's `surface_net.cpp`
([ADR 0673](../../docs/decisions/0673-a-small-network-judges-pictures.md)).

```text
python weigh.py <samples.npz> [--tries 1500] [--net rtx_surface_net.dat out.dat]
```

In: one row for each reviewed texture. `held` (its map was kept out of training), `true` and `told` (numbers of the
families in [`common.py`](common.py.md)'s order; `told` is -1 without a word), `source` (`Place`, `Substance`, `Folder`,
`Object`, `SurfaceProp`, `ModelProp` or empty) and `P` (the network's share of each family). `told` and `source` must come
from the same rules as the converter's `surface_class.h`, `P` from the exported network.

Prints how often names alone, the first network's numbers and the fitted ones are right, near, silent or wrong, on the held-out
maps and on the others, and the fitted numbers; `--net` writes them behind a network's weights ([`weighing.py`](weighing.py.md)). Needs NumPy, and PyTorch for `common.py`; about ten seconds.
Exit codes: 0 done; 1 an error; 2 wrong arguments.
