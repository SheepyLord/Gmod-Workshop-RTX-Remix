# pmx.py

Minimal PMX 2.0/2.1 reader.

Only what texture work needs is decoded: UVs, vertex positions (to tell where
a UV island sits on the body), triangles, the texture table and the materials
(with their face ranges, sphere maps and flags). Bones and physics are skipped
over, never parsed; morphs are read only on request (read_uv_morphs), for models
that switch outfits by sliding UVs across an atlas.

`read_uv_morphs(path, names)` returns the base-UV offsets of the named morphs as
`{morph name: (vertex indices, (n, 2) offsets)}`: a group morph is expanded to the UV
morphs it holds, its weights multiplied (nested groups too; a cycle ends after one pass).
Additional-UV morphs carry no texture coordinates and are left out; a name the model
does not have raises `KeyError`. `with_uv_morphs(model, morphs)` returns a copy of the
model that also holds every triangle whose three vertices a morph moves, at the morphed
UVs, after its material's own triangles; material order, indices and names stay as
they were, so rpai rasterises both outfits of such a model (the per-model `uv_morphs`
setting, 2026-12-01; tool README, "Outfits switched by UV morphs").

Part of the `mmd-remix-pbr` skill ([SKILL.md](../../SKILL.md)); the full method and every option are in [tool/README.md](../../tool/README.md).

Run with the rpai venv's Python (`%USERPROFILE%\.rpai\venv\Scripts\python.exe`).

## Side effects

Reads a PMX file; writes nothing.

## Exit codes

None: a library module, imported by `rpai` (`tool/rpai/cli.py`), not run on its own.
