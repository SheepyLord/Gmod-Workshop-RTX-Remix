# export.py

Turns a trained network into `rtx_surface_net.dat`, the file the converter reads (layouts in `surface_net.cpp`): the
game textures' statistics folded into the weights, 8 bits, a scale and a bias for every output, the answer for a fixed
test picture, and a CRC. A checkpoint of [`student.py`](student.py.md) (`kind` 2) gives layout 2, which keeps the three
parts of every convolution; a checkpoint of the first network gives layout 1.

```text
python export.py <net.pt> <rtx_surface_net.dat>
```

In: the network's `.pt`. Out: the `.dat`, without numbers of its own behind the weights ([`weighing.py`](weighing.py.md)
and [`fit_maps.py`](fit_maps.py.md) add them). For layout 2 it prints how far the 8-bit network is from the trained one.
Runs on the processor; needs PyTorch and NumPy.

Exit codes: 0 done; 1 an error; 2 wrong arguments.
