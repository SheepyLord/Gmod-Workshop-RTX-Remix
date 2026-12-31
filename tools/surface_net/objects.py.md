# objects.py

Fetches texture atlases of 3D models with the roughness and metal their makers gave them: Objaverse 1.0
(`allenai/objaverse` on Hugging Face).

```text
python objects.py [--out /dev/shm/pbr] [--jobs 30] [--processes 4]
```

Which models are looked at: every category and every licence, at least two textures, a file of 0.2 to 120 MB; up to a
number for each category (`WANT`: all of the weapons, thousands of furniture, buildings, machines, vehicles and
characters), the most liked first. Of a model, up to two materials with a colour and a metal-roughness texture of at
least 256 pixels are kept. A material that blends, one of the specular-glossiness kind and one without any variation
are not: there is nothing to learn from them.

Of a file only its table of contents and the textures of such a material are read, not the whole model. Hugging Face
allows 3,000 lookups in five minutes without an account; each model needs one, and the script waits when few are left:
34,000 models take about an hour.

In: the dataset's metadata and `.glb` files. Out: `<out>/ob_<uid>_<n>.npy` (512x512x7 as [`scans.py`](scans.py.md)) and
`<out>/ob.json`: for every atlas its category, `licence`, `authors`, `title`, `link` (the model's uid), `source` and the
share of metal. The list is written again after every 500 models and may be read meanwhile.

Needs NumPy, Pillow and requests. Side effects: network downloads; files of the same name are overwritten. Exit codes:
0 done; 1 an error; 2 wrong arguments.
