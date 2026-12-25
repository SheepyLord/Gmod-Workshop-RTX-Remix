# test_water_textures.py

Tests [`water_textures.py`](../water_textures.py.md): its tags have the hashes and CRCs RTX Water's `cl_data.lua` names, its BC4
blocks decode to what went in, a cut-out covers the same share of its pixels in the smaller pictures, and normals come back out of the
encoding the renderer's materials use.

```powershell
python -m unittest discover -s tools/tests -p "test_water_textures.py"
```

Skipped where numpy, scipy, Pillow or xxhash is not installed. Writes one small set into a temporary folder.
