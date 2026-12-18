# RTX Water on gm_poolrooms: grey, noisy water at a lower Texture Detail (2026-12-18)

Claude, a side session of the coordinating session, on the branch `claude/practical-torvalds-c34449`. Decision:
[ADR 0426](../decisions/0426-tag-textures-keep-their-hash-at-every-texture-detail.md) (0423 on the branch). Merged into
`main` and published on 2026-12-18 on the user's "Merge and publish", with the Texture detail raise
([ADR 0425](../decisions/0425-texture-detail-raised-to-high-for-an-rtx-session.md)).

## The brief

A player's report, relayed by the user on 2026-12-18: "Can I send a screenshot? I'm trying to use the poolrooms map but
the water is gray and noisy, it's never translucent but the wave simulation does work." The user has seen the same,
remembers it working in older versions of the RTX package and believes a default setting changed. Find why RTX Water
draws opaque, grey, noisy water on the poolrooms map, fix it, say which change caused it, and draft a reply.

## The answer

- **The map** is `gm_poolrooms` (Workshop 2849511871, "The Poolrooms"), the map the RTX package's own Poolrooms
  remaster (`gm_poolrooms_rtx` in the fixes part) is made for. The same item also carries `gm_poolrooms_dark`.
- **The cause is Garry's Mod's Texture Detail below High** (Options > Video > Advanced, `mat_picmip` 1 for Medium, 2
  for Low). RTX Water draws water through tag textures: 16x16 textures of random dark pixels whose only job is a
  Remix hash. Its Remix mod replaces each water type's tag with a translucent water material, and it hides the map's
  own water faces by binding a "hidden" tag to them and registering that hash as hidden. Remix hashes a texture's top
  mip as the game uploads it, and Texture Detail below High drops the top mip of every texture that lacks the VTF flag
  `TEXTUREFLAGS_NOLOD`; none of the tags had it. At Medium the tags arrive as 8x8, with other hashes: nothing hides
  the map's own water faces, which then draw as the hidden tag's grey noise over RTX Water's clear surface, and water
  drawn without RTX Water's native module is the bare, unreplaced tag. The waves still move, as the player says.
- **No change in the RTX package caused it.** The tags and the way RTX Water hides the map's water are unchanged since
  the package's first import (2026-10-29), so every published version looks like this at Medium or Low and like it
  should at High or Very High. I found nothing in the package that sets Texture Detail. What differs is the player's
  setting. This machine's saved Texture Detail is Very High (`mat_picmip` 4294967295, -1, in the registry key every
  install shares), and the PoC's game read the convar as 0 (High) without a launch flag; there the water is clear with
  every RTX Water setting I tried. Why the user saw it too is not known from here: their saved Texture Detail is Very
  High today.
- **Fixed in the package** (ADR 0426): the 19 tags of RTX Water and the 11 of the Poolrooms remaster (its own water,
  ceiling lights, void and caustics) carry `TEXTUREFLAGS_NOLOD`. Only the header's flag changes; the pixels, and so the
  hashes everything names, stay the same. A new test holds every tag to it and to its hash.
- **What Texture Detail still breaks:** every Remix replacement keyed by a game texture's hash, which the package
  cannot flag: map remasters' PBR (the Poolrooms remaster's tiles among them), ToPBR, the category lists. Players of RTX
  should keep Texture Detail at High or Very High; the reply below says so.

## How it was found

PoC sessions (public build 27128702, loader 1.1.0, 1920x1080, RTX 5090), each holding the shared PoC lock and run on a
hidden desktop with `tools/poc_session.py`: gm_construct first, then gm_poolrooms mounted from the account's
subscription (`--mount-workshop 2849511871 --change-map gm_poolrooms`), and a probe that read what RTX Water and the
remaster had set up and shot the same views (the map's spawn, the second-largest pool from its side and from above)
under a list of settings in one launch. A scratch driver (`out/poolwater/pool_session.py` in this worktree) kept and
put back the copy's `client.vdf`, `server.vdf` and `config.json`, and for the Texture Detail runs read the shared
registry value before and after (unchanged: each such run sent `mat_picmip -1` before its quit).

| Run | Package | Texture Detail | What it showed |
|---|---|---|---|
| p01 | published `0.0.0-dev.20261218001514+b6db1972` | the copy's own (High) | clear water with the copy's leftover settings (custom colour, IOR 1.099, calm); also ripples, Lua's meshes, the map's own faces and RTX Water off |
| p02 | published | the copy's own (High) | RTX Water's defaults, then Swimming pool, Murky pond and Muddy calm, Murky with ripples, Murky on Lua's meshes: all translucent |
| p03 | published | **Medium (1)** | **the report: grey-teal, noisy, opaque water (native core); flat dark grey (Lua's meshes)**; tags at 8x8, the water's hash `0x2940A0EDAC0FB2DC` |
| p04 | published | High (0) | tags at 16x16, clear water |
| p05 | this branch | Medium (1) | tags at 16x16, clear water with the native core and with Lua's meshes |
| p06 | this branch | Low (2) | tags whole, clear water with the native core, Lua's meshes and ripples |
| p07 | this branch | the copy's own (High) | the same pictures as p02 |
| p08 | this branch, gm_construct | the copy's own (High) | the lake as RTX Water's Lake, rippled, calm and on Lua's meshes |
| p09 | this branch, gm_thermae | the copy's own (High) | the outdoor bath clear, rippled and calm; the indoor bath dark as before |

What the published package does at Medium, measured in p03:

- The tags loaded at 8x8 (`ITexture:Width()` 8, `GetMappingWidth()` 16), the remaster's 64x64 tags at 32x32.
- The RTX fixes' texture tracker gave gm_poolrooms' water material the hash `0x2940A0EDAC0FB2DC` with the static decal
  category (4096, from the fixes' automatic categorisation): XXH64 of the hidden tag's 8x8 mip, computed offline from
  the stored VTF. The hidden tag's own hash, `0x6A9952E3BD87B9EC`, which RTX Water registers as hidden, was not drawn.
- With the native core the water was a grey-teal noisy surface with the windows' reflections and no floor (from
  above, an opaque beige plane); with Lua's meshes, flat dark grey.

Screenshots, before and after at the same views: `out/poolwater/poolrooms-water-before-after.jpg` in this worktree
(rows: published at the copy's own Texture Detail, High; Medium published, native core; Medium published, Lua's
meshes; Medium fixed, native core; Medium fixed, Lua's meshes). Every run's shots and console log are under `out/poolwater/poc/<run>/run/`.

### Leads ruled out on the way

- **RTX Water's recent changes** (ADR 0374, Simulation quality; ADR 0396, a whole sea; ADR 0397, the look): none
  touches the tags or the hiding; the water was clear in p01 and p02 with each setting.
- **The runtime's recent changes** (patch 0139's geometry hashes, the upstream merge 0140): the water is clear at High
  with the published package, which has both. The merge does read an old client's material past its end (next
  section), but that has no visible effect on RTX Water's water.
- **Settings in the package's layers** (the performance tiers, the classic Remix defaults): none sets anything
  translucency or Texture Detail depends on.

## Also found: the runtime reads an old client's material past its end (not this report's cause)

Runtime patch 0140 (the upstream merge of 2026-12-17) kept the checks `hasTextureTransform` and `hasDlssControlMask`
in `toRtMaterialWithoutTexturePreload` (`src/dxvk/rtx_render/rtx_remix_api.cpp`) but no longer uses them, so the
runtime reads every client's opaque and translucent material extension up to `textureRotation`, the fields 0.1000.1
and 0.1000.2 added. Every Remix API client in the package is a 0.1000.1 client built against the fixes' header: RTX
Water's module, the RTX fixes' client module (its Lua material bindings, which the Advanced Material Editor's RTX bridge
and Seamless Portals use) and the debug module. For RTX Water the bytes read are its own `MaterialInfo`, which follows
the 56-byte translucent struct on its stack: the material gets a texture scale of about (0, 7.2e22) and an offset of
about (2.7e11, 0). It shows nowhere I looked: rippled water is in the AnimatedWater category, whose instances ignore a
material's texture transform, and calm water has no texture; Murky pond calm on the native core looked like Murky pond
calm on Lua's meshes. Opaque materials from the fixes' Lua bindings were not checked. The fix is the runtime's (use the
two checks again, a runtime patch with a unit test in `test_remix_api_version.cpp`, a rebuild and an import of
`d3d9.dll`), or each module built against a header that has the fields; left as a follow-up. Details in
[RESEARCH](../RESEARCH.md) ("Texture Detail and the package's tag textures").

## After the fix

This branch's package, `0.0.0-dev.20261218pool1` (built here with `tools/build_package.py`: the published package's
inputs plus the 30 flagged tags; no other package input changed since the published commit), in the PoC, the same
probe and views:

- **Medium (p05) and Low (p06):** the tags loaded at 16x16 and 64x64. gm_poolrooms' water was clear blue-green with
  the native core (calm, from the side and from above, the pool floor through it), with Lua's meshes, and with ripples.
  The pool floor looks plainer than at High: the remaster's PBR tiles replace the game's tile texture by its
  full-size hash, which Medium and Low still halve (the limit in [the answer](#the-answer)).
- **High, the copy's own setting (p07):** the same pictures as the published package's at High (p02), with the native
  core, Lua's meshes and ripples.
- **gm_construct (p08), High:** the lake as RTX Water's Lake type, rippled (its map profile), calm, on Lua's meshes
  and rippled again; the native core with 5,342 tiles.
- **gm_thermae (p09), High:** the outdoor bath as clear turquoise water, rippled (Swimming pool on 5 water materials)
  and calm with its tile floor through it; the indoor bath dark, as ADR 0397 says shaded water stays.

Every session quit normally (exit 0); the shared registry value read 4294967295 before and after each.

## Tests

- `tools/tests/test_remix_tag_textures.py` (new): every tag of RTX Water and of the Poolrooms remaster has
  `TEXTUREFLAGS_NOLOD`; RTX Water's tags hash (XXH64 of the top mip, standard library) to `cl_data.lua`'s values and
  to the materials of its mod layer; the remaster's tags to its mod's materials and its water tag to the hash its Lua
  names; the hidden tag's 8x8 mip to the hash the PoC logged. It fails on the published tags (30 of 30 on the flag;
  the hash checks pass there too, so the fix changed no hash).
- `python tools\inputs.py verify`: 17 parts, 0 problems; `tools\check_repo.py`: OK.

## What was not tested

- The player's own game: their Texture Detail, GPU and branch are not known. The reply asks for their RTX Water
  settings and the main menu's Copy diagnostics, and to try High or Very High.
- The user's sighting: their saved Texture Detail is Very High (the PoC's game reads it as High), which does not show
  the fault; if they saw it at another setting, on another computer or with another add-on, this does not say.
- The dev branch's copy: no native code changed (VTF headers only), so it was not started.
- `gm_poolrooms_dark` and multiplayer were not started.
- The remaster's PBR at Medium or Low stays unmatched (the game's own textures), by design of Remix; not changed here.

## Follow-ups

- **The runtime's over-read** (above): use the two version checks again in a runtime patch with a unit test, rebuild
  and import `d3d9.dll`, and check an opaque material from the fixes' Lua bindings (the Advanced Material Editor's RTX
  bridge) before and after.
- **A notice for RTX players below High Texture Detail**, since map remasters' PBR and ToPBR need it: the user's call
  (the RTX Remix tab of GMod's Problems window, ADR 0335, would be one place).
- **The generators:** RTX Water's `build_water.py` and the Poolrooms remaster's tag writer in the fixes repository
  still write tags without `TEXTUREFLAGS_NOLOD`; a regenerated tag would lose it, and the new test would say so.
- **Two other small textures without the flag:** the RTX fixes' `rtx_lightupdater.vtf` and the Model Hotloader's
  `mmdhl/scmi/normal.vtf`; whether either is matched by its hash was not checked.

## Reply to the player (draft, for the user; not posted)

> Yes, please send the screenshot! It looks like the water's RTX Remix materials aren't being recognised. That happens
> when Garry's Mod's Texture Detail (Options > Video > Advanced) is set below High: the game then loads the small marker
> textures RTX Water uses at half size and Remix no longer knows them. Could you check that setting and try High or Very
> High (and restart the map)? That also matters for map remasters and PBR packs, which only match at full texture size.
> We've also fixed RTX Water so its own water no longer depends on it; that comes with the next update. If it still
> looks wrong at High, please send your RTX Water settings (spawn menu > Utilities > RTX > RTX Water) and the
> diagnostics from the main menu (the RTX Remix diagnostics panel at the bottom right > Copy diagnostics), plus the
> screenshot.
