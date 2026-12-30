# objects.py

Fetches texture atlases of 3D models with the roughness and metal their makers gave them: Objaverse 1.0
(`allenai/objaverse` on Hugging Face).

```text
python objects.py [--out /dev/shm/pbr] [--jobs 90]
```

Which models are taken: licence `by` (CC-BY 4.0) or `cc0`, not age restricted, at least two textures, a file of 0.2 to
45 MB, and one of ten categories (weapons, furniture, electronics, architecture, vehicles, science, food, sports,
heritage, fashion), up to a number for each, the most liked first. Of a model, up to two materials with a colour and a
metal-roughness texture of at least 256 pixels are kept; a material that blends, one of the specular-glossiness kind and
one without any variation are not.

In: the dataset's metadata and `.glb` files. Out: `<out>/ob_<uid>_<n>.npy` (512x512x7 as [`scans.py`](scans.py.md)) and
`<out>/ob.json`: for every atlas its category, `licence`, `authors`, `title`, `link` (the model's uid), `source` and the
share of metal. CC-BY asks for credit: keep this file with whatever is trained on the atlases.

Needs NumPy, Pillow and requests. Side effects: network downloads; files of the same name are overwritten. Exit codes:
0 done; 1 an error; 2 wrong arguments.
