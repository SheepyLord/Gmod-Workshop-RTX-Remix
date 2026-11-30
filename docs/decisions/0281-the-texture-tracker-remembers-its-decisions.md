# 0281. The texture tracker remembers its decisions for a material

Accepted 2026-11-30, the user's "When finished, please proceed to the publish step". Performance round 1, candidate 2 of
[the baseline's list](../handover/perf-round-1-baseline.md), picked by the user on 2026-11-29. Coded by Codex (tasks F1 and F1c), reviewed and measured by Claude.
Measured in the [report](../handover/perf-round-1-report.md).

## Context

The RTX fixes' client module ran 0.8 ms (gm_construct), 2.1 ms (Modern House RTX, and the same in the user's game)
and 3.6-3.7 ms (gm_csgoagency) of every frame on Source's render thread, the thread that limits the large maps at
both resolutions. Its texture tracker hooks every material bind and every sampler call. On each one it lower-cased
the material's name into a new string, tested prefixes, looked `$basetexture2` up by name, compared names as text
and took a recursive mutex.

## Decision

The fixes' eighteenth native patch,
[`bind-cache`](../../packages/fixes/licenses/oversized-skinning/bind-cache/README.md):

- **What a bind decides is kept per material and per Source texture** (2,048 of each): the normalised name, the
  texture group and name-space filter, the displacement debug filter. The cache holds a reference to each, so the
  engine cannot recycle an address under a remembered answer; a slot's serial is retired before its reference is
  released, and a reader keeps its own copy of the facts.
- **What a sampler call accepted is kept** per logical name, stage, D3D pointer, tracker epoch and Source texture
  serial. A verified repeat checks the live dimensions and passes the call on without the tracker's mutex.
- **Everything that can change still takes the original path**: a new or ambiguous observation, a detail overlay
  that queries or sets a category, hash retries, the debug output. Map cleanup, `rtx_flush_textures`, shutdown and a
  material's invalidation retire the remembered observations before the tracker lets go of its textures. No
  replacement, conversion, hash or category verdict is cached.
- Console: `rtx_texture_bind_cache` (1; 0 is the original path), `rtx_texture_bind_cache_check` (0; 1 computes both
  answers on every call and counts and prints the calls where they differ), `rtx_texture_bind_cache_stats`.
  The two switches come from GMod's own console variable factory like the module's others, so that the console and
  Lua can set them; neither is archived.

## Measured (PoC)

- **The same decisions.** With the self-check on: gm_construct with four characters spawned, dancing, removed and
  `rtx_flush_textures` run, 52.8 million calls checked; Modern House RTX 49.4 million; gm_csgoagency 31.5 million;
  no call differed.
- Hits against misses with the cache on: 49.6 million against 1,965 (gm_construct), 59.6 million against 2,806
  (Modern House), 40.8 million against 4,226 (gm_csgoagency); no slot was evicted; 14-16 million calls a launch
  skipped the mutex.
- Switched back and forth inside one launch at 1600x900 (window without focus, busy computer): gm_csgoagency: the
  render thread's CPU 15.2 ms a frame with the cache and 19.2 ms without, the frame 4.2 and 5.0 ms longer without it
  in the two undisturbed rounds; Modern House: render thread 9.1 against 10.9 ms, frame 0.8-1.4 ms longer;
  gm_construct with characters: 0.2 ms.
- The round's benchmark (2026-11-30, [report](../handover/perf-round-1-report.md)), four rounds in one launch: at
  1920x1080 on the low tier the frame was 2.4-3.3 ms longer without the cache on gm_csgoagency (14.6 against
  17.4 ms) and 1.3-1.6 ms longer in Modern House's courtyard (9.9 against 11.3 ms). At 3840x2160 the GPU sets both
  frames: the render thread did 1.3-1.8 ms less work a frame with the cache and the frame did not get shorter
  (gm_csgoagency's was 0.2-0.5 ms longer in all four rounds, the GPU 96 against 93 % busy).
- The picture is the same in every scene (state against state inside the noise of two captures of one state).

## Consequences

- The module still ships compiled without optimisation (its pinned `ReleaseWithSymbols` configuration is `/Od`),
  so that this change could be measured alone. An optimised build is a separate decision; its measurement is in the
  round's report.
- The cache holds references to at most 2,048 materials and 2,048 textures until they are evicted, the map is
  cleaned up or the textures are flushed.
- The module's hooks run on every draw: a wrong remembered answer would be a wrong material category in the
  picture. The self-check is the tool to find one in a scene that looks wrong, and the first switch is the way back.
