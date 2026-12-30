# scans.py

Fetches material scans and keeps each as a 512x512x7 byte array: colour (3), slopes of the DirectX normal map (2),
roughness, metal.

```text
python scans.py cc0 [--scans /content/cc0] [--scan-list /content/cc0.json] [--jobs N]
python scans.py matsynth [--out /dev/shm/pbr] [--jobs 40]
```

`cc0`: the CC0 material scans of ambientCG and Poly Haven at 1K, and the maps of Poly Haven's models. In: the two
sites' public APIs. Out: `<scans>/<name>.npy` and the list of scans kept (name, categories, kind, which maps it has).
`--jobs` is the number of downloads at once: eight a processor, at least 40. An asset without the maps or one that
fails is left out; the first failures are printed.

`matsynth`: the `train` and `test` files of MatSynth (`gvecchio/MatSynth` on Hugging Face). Only a material whose
licence is exactly `CC0` or `CC-BY` is taken: part of the dataset is CC BY-NC-ND, from which nothing may be made. A
material whose source names ambientCG or Poly Haven is left out too, because `cc0` has it. Both are decided from the
metadata, before the pictures are read; a row group that also holds a material to take is downloaded as a whole, and the
others in it are not opened. Out: `<out>/ms_*.npy` and `<out>/ms.json`, with licence, authors, source and link of every
one. A file that cannot be read is tried eight times. Needs pyarrow and fsspec.

Both need NumPy, Pillow and requests. Side effects: network downloads; files of the same name are overwritten.

Exit codes: 0 done; 1 an error; 2 wrong arguments.
