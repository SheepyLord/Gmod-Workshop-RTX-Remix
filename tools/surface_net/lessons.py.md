# lessons.py

Puts together what [`teach.py`](teach.py.md), [`student.py`](student.py.md) and [`fit_maps.py`](fit_maps.py.md) learn
from and are measured on. Run alone, it counts it.

```text
python lessons.py [--scans DIR] [--scan-list FILE] [--pbr DIR] [--reviewed ZIP] [--stock ZIP] [--workshop ZIP]
                  [--workshop-pbr ZIP]
```

The same options, with the same defaults, are taken by the three scripts above.

In:

- `--scans`, `--scan-list` (`/content/cc0`, `/content/cc0.json`): [`scans.py`](scans.py.md) `cc0`.
- `--pbr` (`/dev/shm/pbr`): `ms.json` and `ms_*.npy` of `scans.py matsynth` (may be absent), `ob.json` and
  `ob_*.npy` of [`objects.py`](objects.py.md) (required).
- the four picture archives ([README](README.md#the-picture-archives)).

Licences: of `ms.json` only entries with `CC0` or `CC-BY` are taken, of `ob.json` only `cc0` or `by`. Anything else, or
no licence, is left out.

Held out of training: of the scans and MatSynth a tenth by name, of the models' atlases one in 40, of the add-ons' own
maps one in 12, of the reviewed textures those marked `held`. A Workshop picture that looks like a held-out one is left
out.

Out: the counts on the screen. Side effects: `<pbr>/ws/*.npy` (the add-ons' maps unpacked, once) and
`<pbr>/obstat.json` (a cache of figures on the atlases). Remove both after changing those inputs. Needs PyTorch and a
graphics card, NumPy and Pillow.

Exit codes: 0 done; 1 an error; 2 wrong arguments.
