# 0426. Tag textures keep their Remix hash at every Texture Detail

- **Status** Accepted 2026-12-18 (package only), from the coordinating session's brief on a player's report relayed by
  the user: "the water is gray and noisy, it's never translucent but the wave simulation does work" on the poolrooms
  map. The user has seen the same. Merged into `main` and published on the user's "Merge and publish" the same day,
  with [ADR 0425](0425-texture-detail-raised-to-high-for-an-rtx-session.md)'s raise of Texture detail in RTX starts.
- **Scope** Package data only: the 19 tag textures of RTX Water (`packages/fixes/.../rtx_water/materials/rtx_water`)
  and the 11 of the Poolrooms remaster (`.../gm_poolrooms_rtx/materials/poolrooms_rtx`) get one VTF header flag, and a
  test. No Lua, mod layer, loader, runtime or native module changes.
- **Number** 0426, numbered 0423 on its branch (`claude/practical-torvalds-c34449`): `main` took 0423 and 0424 while
  it was open, and 0425 is the Texture detail raise's, merged first. 0421 is left free, 0400-0415 are the unmerged
  character kits branch's.

## Context

RTX Water does not draw water with the map's material. It binds **tag textures**, 16x16 textures of random dark pixels
whose only job is a Remix hash:

- one tag per water type and wave pattern (18) on the surface it draws itself without its native core (Lua's meshes),
  or on the map's own faces with `rtx_water_mesh 0`; its Remix mod `rtx_water` replaces each tag's hash with a
  translucent water material;
- the hide tag `rtx_water/hidden` on the map's own water faces whenever it draws the surface itself (the native core
  or Lua's meshes); it registers that hash as hidden (`RemixMaterial.SetHashCategory`).

The Poolrooms remaster (gm_poolrooms, Workshop 2849511871) does the same for its water (without RTX Water), its north
hall's emissive ceiling panels, the void and the caustics on the pool floors.

Remix hashes a texture's top mip as the game uploads it: XXH64, seed 0, of the BGRA pixels. All 19 of RTX Water's tags
hash exactly to the values its `cl_data.lua` registers, and the remaster's 11 to its mod's materials. Garry's Mod's
**Texture Detail** below High (`mat_picmip` 1 for Medium, 2 for Low) loads every texture without the VTF flag
`TEXTUREFLAGS_NOLOD` (0x200) without its top mip, and none of the 30 tags had it:

- In the PoC (public build 27128702, the published package `0.0.0-dev.20261218001514+b6db1972`), started with
  `+mat_picmip 1`, the tags loaded at 8x8 (`ITexture:Width()` 8, `GetMappingWidth()` 16). gm_poolrooms' water
  materials carried the hash `0x2940A0EDAC0FB2DC`, XXH64 of the hide tag's 8x8 mip, not `0x6A9952E3BD87B9EC`: Remix
  did not hide it, and the RTX fixes' automatic categorisation had made it a static decal (category 4096).
- The water was what the player saw: with the native core, a grey-teal, noisy surface through which no pool floor
  showed, the waves moving in it; with Lua's meshes, a flat dark grey (the tag itself, unreplaced).
- At `mat_picmip 0` (High), which the PoC's game also read without a launch flag, the tags loaded at 16x16 and the
  water was clear with every water type, with the native core, Lua's meshes and the map's own faces, calm and rippled.

The tags and the hide mechanism are unchanged since the package's first import (2026-10-29), so at Texture Detail
Medium or Low RTX Water has looked like this in every published version. No package change made it appear; what
differs is the player's setting. This machine's saved Texture Detail is Very High (4294967295, -1, in the registry
key every install shares), and the PoC's game read the convar as 0 without a launch flag: both at or above High.

## Decision

1. **Every tag texture carries `TEXTUREFLAGS_NOLOD`**, the VTF flag that exempts a texture from Texture Detail
   (`mat_picmip`): the game always loads its top mip, so its hash is the same at every Texture Detail (measured at
   Medium and Low). Only the header's flags change
   (0x2000 to 0x2200); the pixels, and so the hashes `cl_data.lua`, the mod layers and the remaster's Lua name, stay.
2. **A test holds them to it** (`tools/tests/test_remix_tag_textures.py`): each tag of both folders has the flag
   (it fails on the 30 published tags), each RTX Water tag's top mip hashes to its `cl_data.lua` entry, each water
   type's and each remaster tag's hash is a material of its mod layer, the remaster's water tag is the hash its Lua
   names, and the hide tag's 8x8 mip has the other hash the PoC logged.
3. **New tags get the flag too.** A tag made later (by RTX Water's generator in the fixes repository, by a map
   remaster's tools) is written with `TEXTUREFLAGS_NOLOD`; the fixes' `build_water.py` still writes them without it, so
   the package's copies differ from its output by this record, as for ADR 0397.

## Consequences

- RTX Water and the Poolrooms remaster's own surfaces look the same at every Texture Detail. Measured in the PoC:
  gm_poolrooms at `mat_picmip` 1 and 2 with this branch's package (the [report](../handover/poolrooms-water-report.md)).
- What Texture Detail still changes: every Remix replacement keyed by a **game** texture's hash. A map remaster's PBR
  (the Poolrooms remaster's tiles, Modern House, the map packs), ToPBR's maps and the texture categories in `rtx.conf`
  match a texture only at the size it was captured at, so at Medium or Low they stop matching, and the game's own
  textures cannot carry this flag. Players of RTX should keep Texture Detail at High or Very High; a notice in the
  package for lower settings is left to the user.
- Two other small textures in the package have no flag: the RTX fixes' `rtx_lightupdater.vtf` and the Model
  Hotloader's `mmdhl/scmi/normal.vtf`. Whether either is matched by its hash was not checked.
- The 30 files are stored again in Git LFS (about 50 KB).
