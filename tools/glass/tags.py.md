# tags.py

The glass add-on's **tag textures**: 16 x 16 VTFs whose only job is to have a Remix hash of their own. The add-on's
materials (`nlglass/<name>`) use them, and the glass part's Remix mod (`rtx-remix/mods/nlglass_rtx`, written by
[`materials.py`](materials.py.md)) has the real material behind each hash.

```powershell
python tools/glass/tags.py                 # prints the hash of every tag
python tools/glass/tags.py --out <folder>  # and writes <name>.vtf there
```

- A tag's pixels come from SHA-256 of `nlglass/<name>/<number>`: the same file on any machine. A tag's **name must never
  change**: its hash would, and the material behind it would be lost.
- `TAGS` names them all, with what is drawn with each. `dust` is no tag: a torn white cloud of 128 x 128, drawn as it is, which
  the renderer lights as any blended sprite; `--out` writes it too. Its hash stands in `rtx.particleTextures`
  (`packages/runtime/layers/classic_remix_defaults.conf`): change the picture and you change that line.
- `texture_hash(name)` is XXH64 (seed 0) of the largest mip's bytes, as the runtime hashes a texture
  (`tools/tests/test_glass_look.py` checks it against published test vectors); `vtf(name)` is the file: VTF 7.2, BGRA8888,
  all mips, **NOLOD**, or Texture Detail below High would load it without its largest mip under another hash
  ([ADR 0426](../../docs/decisions/0426-tag-textures-keep-their-hash-at-every-texture-detail.md)).

**Needs** numpy. Reads nothing; writes only into `--out`. **Exit:** 0.
