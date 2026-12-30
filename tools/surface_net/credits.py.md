# credits.py

Writes [`CREDITS.tsv`](CREDITS.tsv): title, author and address of every work under CC-BY whose textures the network learned
from ([ADR 0674](../../docs/decisions/0674-a-second-network-that-knows-weapons-and-props.md)).

```text
python credits.py ob.json ms.json CREDITS.tsv
```

In: the lists that [`objects.py`](objects.py.md) and [`scans.py`](scans.py.md) keep, with the licence of each. Needs only
Python. Exit codes: 0 done; 1 an error; 2 wrong arguments.
