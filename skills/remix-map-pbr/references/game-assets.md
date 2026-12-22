# Game assets without a map: weapons and items

The map pipeline also remasters what the game itself ships: Half-Life 2's and GMod's weapons (view and world models) and
the spawn menu's entities (ammunition, health kits, batteries, chargers, mines), in every map. The first and only one is
Half-Life 2 PBR RTX (`source/hl2_pbr_rtx/tools`, branch `claude/hl2-pbr-rtx` of the user's fork, 2026-11-26;
`docs/HL2_PBR_RTX.md` there). Its cut at 2048 ships in the RTX package as the part `packages/hl2-pbr-rtx` ([its
README](../../../packages/hl2-pbr-rtx/README.md) has the commands that refresh it; ADR 0269). This file holds what
differs from a map; the stages after the inventory are the map pipeline's, at the state of gm_boreas's with `lod_skip`.

## Scope

The user limited it to "the spawnable prop entities only (not NPCs)" and the weapons. `inventory_models.py`'s `NPCS =
False` keeps the NPCs' bodies, faces and the citizen models out; the NPCs' own weapons stay in. The player models' hands
came out for the package's size (`HANDS = False`): six hands models with 13 textures at 4096 were 542 MB of 2.87 GB, for
the one model on screen at a time. The Half-Life 2 `v_*` view models' own gloves (`v_hand_sheet`) are drawn whatever the
player model: they stay.

A change of scope needs no new encode or answer: `compose.py` drops what `textures.json` no longer lists, `build_mod.py`
prunes the files no layer names, `deploy.py` removes them from the game's copy.

## Inventory from the game's spawn lists

- There is no BSP to read. The game says what it spawns: `spawn_inventory.py` (server realm, the game running a map)
  creates every entry of `list.Get("Weapon")`, `list.Get("SpawnableEntities")` and `list.Get("NPC")` once and records
  its models, and the hands of every player model (`player_manager.TranslatePlayerHands`). Vanilla means the "Half-Life
  2" and "Other" categories; add-ons' entries are left out by category and class.
- GMod's engine weapons draw `c_*` view models; many scripted weapons use the Half-Life 2 `v_*` ones: take both.
- `inventory_models.py` writes the map inventory's shape (`materials`, one pseudo-map `hl2`), so `tex_jobs.py`,
  `oai_tex.py`, `compose.py` and `build_mod.py` run unchanged.
- **VMTs choose textures in DirectX-level blocks** (`">=dx90_20b" { $basetexture ... }`): the Combine soldiers' sheets,
  the citizen turrets' skins. The offline parser does not evaluate them, and an RTX session runs the DirectX 7 shaders,
  which take the low branch. `live_material_params.py` asks the game what each material draws, and `inventory_models.py`
  merges it.

## Classes and maps

- A weapon sheet mixes steel, paint, polymer and rubber, so one class per texture cannot say metal. `compose.py`'s
  `metal_mask` puts metal where Source's specular mask passes `lo..hi` and the colour is grey (saturation under
  `sat[0]`, none above `sat[1]`), smooths it a little, and `metal_lift` raises the metal parts' albedo toward a metal's
  reflectance (Source darkened its steel for the cubemap's highlight). The mask is the `$envmapmask`, the base alpha
  (`$basealphaenvmapmask`, `$basemapalphaphongmask`) or the bump map's alpha (the phong mask, or
  `$normalmapalphaenvmapmask`).
- Without any specular mask (the chargers, the HEV suit, most world models) `metal_mask`'s `nomask` lets the colour
  decide: mid and light greys metal, dark polymer and rubber not. White and near-white is paint, not bare metal (`lum`,
  sRGB luminance 0.72-0.86): the health kit's white panels came out chrome before it.
- Classify by what the model draws, not by the texture's name: `chell_torso_diffuse` holds a whole torso, but only
  `c_arms_chell` draws it, and only its bare arms show: skin, not cloth.
- Recipes: `gun` (steel and polymer, metal by mask, emission from `$selfillum` masks), `gun_painted` (metal only where
  the paint is worn), `gun_metal`, `brass`, `machine` (the Combine's devices, chargers, mines, the HEV suit),
  `cardboard`, `skin`, `fabric`, `gear` (gloves and armour), `flesh`, `light`.
- **Rule order:** the hands live in `models/weapons/c_arms_*`; their rules must come before the general
  `^models/weapons/` rule, or the hands become weapon steel.
- `ai_tex.py` runs its 4x upscaler only when the target is at least twice the source: a 2880 px OpenAI answer goes to
  4096 by Lanczos, not up 4x and back down.
- No parallax on model UV islands (their seams show).
- **Glows in the game's own colours** (`emit_source` on `gun` and `machine`): the whole `$selfillum` mask emits in the
  original texture's colours. Lighting only the re-rendered albedo's brightest texels under the mask left the medkit's
  green vial dark with yellow flecks.
- **A glow tinted per player stays with the runtime.** The physics gun's view sheet (`v_superphyscannon_sheet`) takes
  the player's weapon colour through GMod's `PlayerWeaponColor` proxy; under Remix the RTX fixes'
  `cl_physgun_color_sync.lua` hands it to the runtime's legacy emissive path (`rtx.legacyEmissiveColorsString` per
  texture hash), which lights the albedo under its alpha. A replacement with an emission map of its own suppresses that
  path: the gun glowed white whatever the colour. Such a texture gets `legacy_glow` (`tools/overrides.json`): no
  emission map, the original glow mask in the albedo's alpha. Check it with another colour (`cl_weaponcolor "2.0 0.3
  0.2"` glows red). Give the albedo an alpha nowhere else: on a legacy-emissive draw an opaque alpha lights the whole
  surface.
- **Check every detail-baked source before it goes to OpenAI**: compare its mean with the plain source's. A weapon's
  `$detail` can be an effect layer (the super gravity gun's glow), and a hands sheet can carry another model's skin
  detail: baked in, they halved one sheet's brightness and left another near black, and the image model kept the
  darkness faithfully. `JOB_OVERRIDES` `{"detail_bake": False}` sends the plain source.
- **Hashes:** two of these textures are drawn at a smaller mip than the file's (`lod_skip`,
  [remix-hashes-and-layers.md](remix-hashes-and-layers.md)). For the live check draw every model and skin; the RTX
  fixes' `RemixCategoryManager.ForceTrackTexture` draws a material off screen.

## Sizes

`GROUP_SIZE` in `tex_jobs.py`: view models and hands 4096, world models and items 2048, small parts at 8 times their
source. The 4096 view-model sheets bought nothing visible: on the PoC at 3840x2160 the 2K version's views differed from
the full version's by 0.7-1.6 of 255, within the noise between sessions, and 1:1 crops look alike. **Make weapon sheets
at 2048 unless a closer view needs more.**

`pack_mod.py --max-side 2048` packs the same mod with every texture at most 2048 on its longer edge: the DDS files leave
out their top mips (no second encode), in a package and mod folder of their own (`--folder`, `--mod-label` name another
copy). 2.33 GB became 1.03 GB. Only this project's `pack_mod.py` has these options.

## OpenAI's moderation and firearms

The image edit endpoint refuses some firearm textures as "illicit" (`moderation_blocked`): 10 of 80, the pistol's, the
.357's and the AR2's view sheets among them. The image decides: with the prompt reworded to materials only ("machined
dark steel, anodised aluminium, hard polymer and stippled rubber") the SMG's sheet went through and the pistol's was
refused again. Do not try to get around it (tiles, crops): a refused texture keeps the local upscale and gets the same
PBR maps. List them in `work/oai_blocked.json` so they are not sent again.

63 answers of the 80 textures were kept, 15 of them by eye, for $8.41. Send the core of a request first and its broader
parts last: the first run had already answered 131 NPC textures ($9.98, unused) when the user narrowed the scope.

## The mod's folder sorts first

Several map remasters and content packs replace a few of these assets as props of their maps. The folder that sorts
first owns a shared hash, so the asset pack's folder is `!hl2_pbr_rtx` (its packed copies `!hl2_pbr_rtx_pack`,
`!hl2_pbr_rtx_pack_2k`, and `!hl2_pbr_rtx_shipped_2k` in the RTX package): they sort before the map packs, the full
version before the smaller ones. What another mod does deliberately stays its own: the chargers' glass is classed
`skip`.

## Before and after: the showroom

`showroom.py views <label>` shoots every weapon from the player's eyes, `showroom.py models <label>` every world model
and item as a `prop_dynamic` in front of a camera framed on its bounding box, one at a time, the same framing in every
session (the spot in `work/showroom_spot.json`). A stock session (the mod's folder not in the game) and a remaster
session then compare view for view: `showroom.py compare <before> <after>` writes the docs' pairs.

- Every pass holds the sky at 14:00. A pass at another hour differed by 28-44 of 255, where the same hour gave 1.5-2.5.
- The sky's settings outlast a session in the PoC's `garrysmod/cfg/client.vdf` (`nativeloader_weather`,
  `nativeloader_sky_enhanced`, the clock): another weather was 14-24 of 255 apart. For a comparison across sessions,
  shoot the reference again in the same sky.
- Check a doubtful view against a stock session of the same day before blaming the mod: a test install can change too.
- Small items need the camera close (12 units at least); an NPC needs `DropToFloor` and its idle sequence
  (`SelectWeightedSequence(ACT_IDLE)`), or with `ai_disabled 1` it floats in its reference pose.

## Workshop screenshots without a map

`beauty.py shoot [name ...]` shoots compositions from `tools/workshop_hl2.json`: first-person views (the weapon given
and selected, the HUD hidden) and still lifes of world models and items spawned for the shot (`physics` ones dropped and
frozen once they settle), each at its own hour. On gm_construct the plaza east of the spawn and its red wall work as a
set: 19.0 is golden light with long shadows, 19.6-19.9 dusk, when the glows carry the picture (the physics gun, the AR2,
the medkit). `workshop_shots.py export hl2 ...` makes the 1920x1080 copies.
