# weighing.py

The twenty-one numbers that belong to one network: how names and its picture are weighed, from where on its metal counts, and
how much of its roughness is taken. They are the struct `Weighing` of the converter's `surface_net.cpp`, in its order
([ADR 0673](../../docs/decisions/0673-a-small-network-judges-pictures.md)). The first network's stand there; a later one
carries its own behind its weights in `rtx_surface_net.dat`, and the converter checks them when it loads the file.

```text
python weighing.py <rtx_surface_net.dat>                                  show them
python weighing.py <rtx_surface_net.dat> <out.dat> metalFrom=0.7 up=0.6   write the file with others
```

[`weigh.py`](weigh.py.md) and [`fit_maps.py`](fit_maps.py.md) fit them and write them with `read()` and `write()`. Needs
only Python. Exit codes: 0 done; 1 an error (a damaged file, a number out of its range); 2 wrong arguments.
