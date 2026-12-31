# fit_maps.py

Fits two things a network's file brings with it ([`weighing.py`](weighing.py.md)): from where on its metal counts on
weapons and gear and how bright a colour must be for it (`metalFrom`, `metalBright`), and how much of its roughness is
taken (`spreadSure`, `spreadUnsure`, `down`, `up`). They are fitted on held-out materials with their own maps.

```text
python fit_maps.py gather [--out /content/calib.zip] [the path options of lessons.py]
python fit_maps.py fit <rtx_surface_net.dat> [out.dat] --header surface_class.h --tool convert_tool.exe
                       [--calib calib.zip] [--work .] [--threads 10]
```

`gather` runs on the training machine. In: the inputs of [`lessons.py`](lessons.py.md). Out: `--out`, at most 260
held-out scans, 260 props, 260 weapons and 400 add-on textures: pictures (all but the add-on ones made to look like game
textures), `truth.npy` (roughness, metal, filled share at 64x64) and `index.json`. Needs PyTorch and a graphics card.

`fit` runs on a PC. In: the network's file, `gather`'s archive, `surface_class.h` of the converter's source (the classes
and their lowest roughness) and `convert_tool.exe`, built from [`convert_tool.cpp`](convert_tool.cpp). Prints the
roughness error of the recipe alone, the network alone, the first network's numbers and the fitted ones, and for each
threshold and brightness how often a claim of metal is right. The tool is as sure of every surface as the game is of a weapon (0.88). The pair is taken that finds most while claims on weapons and
add-ons are right four times in five and hardly a sheet has a tenth of its area wrong; else 2 (never). A roughness that is
too shiny counts three times. With `out.dat`, writes the network with these numbers. Needs NumPy, Pillow, and PyTorch for
`common.py`.

Side effects: `calib.raw`, `calib.cls`, `calib.bin` and `fit_tmp.dat` in `--work`. `calib.raw` is made only when it is
not there: remove it when the archive changes.

Exit codes: 0 done; 1 an error (the tool failed, a damaged file); 2 wrong arguments.
