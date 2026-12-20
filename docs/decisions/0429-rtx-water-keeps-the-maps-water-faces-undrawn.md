# 0429. RTX Water keeps the map's own water faces undrawn, and checks its tags

- **Status** Accepted 2026-12-19 (package only), from GitHub issue 46 (an RTX 5070 Ti, RTX Water grey and noisy on
  every map) and the user's question after the investigation: "Could we ship some changes to better guard or avoid
  this issue?"
- **Scope** RTX Water's Lua in the fixes part (`cl_core.lua`, `cl_menu.lua`), the CRC-32 of each tag in its
  `cl_data.lua`, two translated panel lines, tests. No tag texture, mod layer, loader, runtime or native module
  changes.
- **Relates to** [ADR 0426](0426-tag-textures-keep-their-hash-at-every-texture-detail.md) (the tags' NOLOD flag) and
  [ADR 0425](0425-texture-detail-raised-to-high-for-an-rtx-session.md) (Texture detail raised in RTX starts).

## Context

RTX Water draws every water surface itself: its native core (persistent Remix instances) or, without it, Lua's meshes,
both with the water type's tag texture, which its Remix mod replaces with a translucent water material. The map's own
water faces must then not show. Until now RTX Water kept them away only through Remix: it bound the hide tag
`rtx_water/hidden` (16x16 dark noise) to the map's water materials and asked the RTX fixes to put that tag's hash,
`0x6A9952E3BD87B9EC`, in Remix's hidden category (`RemixMaterial.SetHashCategory`). When that fails, the faces draw as
the tag's grey noise over RTX Water's clear surface, its waves poking through: the issue's screenshot, and the 12-18
report at Texture Detail Medium ([ADR 0426](0426-tag-textures-keep-their-hash-at-every-texture-detail.md)).

The issue's player has the package of 2026-12-19, whose tags carry NOLOD; on the same package and the Medium tier the
PoC's gm_poolrooms is clear, so something in their game breaks the hiding. Ways it can break, all outside what
RTX Water could see:

- **The category goes away.** `SetHashCategory` adds the hash through the Remix API's `AddTextureHash`, which the
  runtime writes into its **user layer**, the layer `user.conf` is loaded into (`mutateTextureHashOption`,
  `rtx_fork_api_entry.cpp`); a removal is a negative entry there. Anything that rewrites that layer (a reset in the
  Remix menu, a layer of higher priority with a negative entry) drops RTX Water's hash until its next start.
- **The call is refused.** The binding throws when the Remix API is not initialised and returns false when the runtime
  refuses a hash; RTX Water called it inside `pcall`, ignored both, and marked the categories as set for good.
- **The game loads another copy of the hide tag.** RTX Water is a loose folder, `garrysmod/addons/rtx_water`; a file of
  the same path in `garrysmod/`, in a loose add-on folder that wins the lookup or in a Workshop add-on is what the
  game loads, with other pixels or without NOLOD, and so another hash.
- **No way to check.** `RemixConfig.GetConfigVariable` reads `rtx.conf` from disk, not the runtime's resolved value, so
  Lua cannot see whether the hash is in Remix's hidden list.

Source has its own way to leave a surface out: a material's `MATERIAL_VAR_NO_DRAW` flag (4), which `CMaterial::DrawMesh`
checks before every draw. RTX Water already uses it for the engine's water effect sprites, and the Poolrooms remaster
for world faces it redraws with corrected mapping.

PoC run g1 (public build 27128702, loader 1.1.0, this branch's package `0.0.0-dev.20261220021906+ac59e071`, Medium
tier, gm_poolrooms with its 33 water materials and the native core), one launch, five states at three views:

| State | The map's faces | Hidden category | Picture |
|---|---|---|---|
| new | no-draw flag and hide tag | set | clear water, the pool floor through it |
| new, category removed | no-draw flag and hide tag | **removed** | clear water, the same as with it |
| old, category removed (the published RTX Water) | hide tag only | **removed** | **the issue: grey noise, an opaque beige plane from above, no floor** |
| old, category set again | hide tag only | set | clear water |
| new again | no-draw flag and hide tag | set | clear water |

The flag leaves the world below the water drawn in the main view (the floor shows): what makes Source draw it is the
material's translucent flag, which stays.

PoC run g3, the same map with a loose add-on `aaa_rtxwater_stale` whose `hidden.vtf` has no NOLOD and other pixels:
the game loaded that copy, not the package's (CRC-32 1829802552 against 2868071361), with the hidden category set.
The published RTX Water showed the issue's picture again, this one stayed clear, and its self-check named the
folder on gm_construct and on gm_poolrooms. An old copy of RTX Water's files is enough to cause issue 46.

## Decision

1. **The map's own water faces are not drawn while RTX Water draws the water.** Each world water material it redraws
   (and its `$bottommaterial`) gets `MATERIAL_VAR_NO_DRAW` beside the translucent flag, with the hide tag still bound,
   so a lost category, a refused call or another copy of the hide tag can no longer show them. Water on brush
   entities, which RTX Water does not redraw, and every face with `rtx_water_mesh 0` or a surface too large for Lua's
   meshes, keep drawing with the water tag; the flag RTX Water set comes off then, and a material's own no-draw flag
   stays. Stopping puts the original flags back; materials an earlier map left changed are put back at the next map's
   start, now also when RTX Water stays off there and when only the no-draw flag is left.
2. **Categories Remix refused are tried again.** A call that raised or returned false no longer counts as done; the
   maintenance timer (every 5 seconds) tries again until all are taken. The console says once that they were not
   taken and once when they are.
3. **A self-check of the tags.** Three seconds after the start, RTX Water reads each of its 19 tag files as the game
   loads it (`GAME`) and compares its CRC-32 with the one `cl_data.lua` now records beside each hash. A file that
   differs is not the RTX package's: the console names it with its CRC, the package's and the size it loaded at, and
   where other copies are (`garrysmod/` itself, loose folders under `garrysmod/addons` other than `rtx_water`,
   mounted Workshop add-ons by their title as a search path).
4. **Where a player sees it.** `rtx_water_status` adds what draws the map's faces, whether the categories are set,
   the tag check, `mat_picmip`, `r_waterforceexpensive` and `mat_dxlevel`: what we had to ask issue 46's player for
   comes with the console output of a report. RTX Water's settings panel shows a red line for a tag copy or untaken
   categories, in the six languages of the package's catalogs.

## Consequences

- The issue's picture cannot come from the map's faces any more, whatever Remix does with the hide tag's hash. A wrong
  copy of a **water** tag still leaves RTX Water's own surface unreplaced (the native core's API material does not need
  the tags; Lua's meshes and `rtx_water_mesh 0` do), and the self-check names that copy instead of leaving the player
  to guess.
- Cost: the check reads 19 files of 1,444 bytes once a map, 1.9 ms in g1; the search for copies runs only when a file
  differs (0.5 ms without one). The maintenance timer's category call is skipped once the categories are set.
- Not covered: the main menu's diagnostics panel is the loader's and does not include RTX Water's findings (a loader
  change, which needs the user's approval); Lua still cannot read Remix's resolved hidden list (the runtime offers it
  through the API's `GetConfigVariableResolved`, which the RTX fixes' module does not expose).
- Tests: `tools/tests/test_rtx_water_health.py` runs the shipped Lua under LuaJIT (faces undrawn and drawn again,
  categories tried again, an old copy named with where copies are, an earlier map's water put back with RTX Water off;
  three of its scenarios fail on the published RTX Water), and `test_remix_tag_textures.py` holds each recorded CRC
  to its stored VTF.
