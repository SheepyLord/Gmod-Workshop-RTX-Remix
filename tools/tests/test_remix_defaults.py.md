# test_remix_defaults.py

Unit tests for [`remix_defaults.py`](../remix_defaults.py.md), run by `tools\test.ps1` (unittest
discovery in `tools\tests`). They use small config files in a temporary folder (under `out\tmp` when
it exists) and delete it.

- An ordinary option takes the stronger file's value, in first-seen key order.
- Texture-hash sets combine like Remix layers: a stronger file's `-0x..` removes, its `0x..` adds back,
  and net removals stay as `-` tokens.
- A non-hash value replaces a set.
- Captured player/body texture lists are omitted from the shipped defaults; unrelated world lists remain.
- Frame generation stays off and path bounces are 1 to 12 whatever the inputs say (ADR 0037, ADR 0051),
  also when no input names them.
- The radiance cache learns the light itself (`rtx.neuralRadianceCache.learnIrradiance` off) whatever the inputs say, and neither
  smaller tier's layer names that option ([ADR 0730](../../docs/decisions/0730-the-radiance-cache-learns-the-light-itself.md)).
- The 15 options no runtime of the package declares (`INERT`: the classic install's old exposure, local tonemap and
  bloom options, `rtx.tonemap.finalizeWithACES`, `rtx.occluderTextures`) are left out of a merge while the options
  around them stay, and no packaged layer holds one ([ADR 0447](../../docs/decisions/0447-classic-options-no-runtime-reads.md)).
- Smoke, spray and rain (`SPRITES`) leave every decal list and stand in the particle list, whatever the inputs say, and so it
  is in the packaged layer (ADR 0571).
- The packaged layer, `packages\runtime\layers\classic_remix_defaults.conf`, regenerated from itself
  comes out byte for byte the same, and holds every pinned value: nothing in it is typed by hand
  where the generator would write another value (the 12/1 bounces once were).
- `main` writes the layer with its header, and returns 1 for a missing input.

No game, network or install is touched. Exit codes are unittest's.
