# Material standards and the evidence behind them

The class values are the built-in defaults in `tool/rpai/classify.py`, set from in-game measurements on this project's
Garry's Mod RTX. A standard changes only with a new full-body AABB and the user's decision
([testing-protocol.md](testing-protocol.md)). What one model needs belongs in `tool/presets/models/<model key>.json`.
Numbers are on the 0-255 scale of the screenshots unless they say otherwise.

## Class table (defaults)

| Class | rough | rough_ai | metal | normal | Extra | Notes |
| --- | --- | --- | --- | --- | --- | --- |
| default | 0.65 | 0.6 | 0 | 0.7 | | unknown parts |
| cloth | 0.78 | 0.6 | 0 | 1.44 | | `presets/mild_normals.json`: 0.9 |
| stockings | 0.55 | 0.4 | 0 | 0.5 | | nylon, pantyhose (`袜`, `siwa`); the user prefers a satin 0.42 with the aggressive style |
| leather | 0.42 | 0.5 | 0 | 1.12 | | shoes, belts, collars; `mild_normals.json`: 0.7 |
| rubber | 0.22 | 0.2 | 0 | 0.3 | | latex |
| hair | 0.40 | 0.35 | 0 | 0.35 | | |
| metal | 0.28 | 0.5 | 1 | 0.6 | | trims, chains, jewellery, painted gold through region rules |
| gem | 0.05 | 0 | 0 | 0.2 | | glass, crystal, jade |
| nail | 0.25 | 0.1 | 0 | 0.1 | | |
| skin | 0.70 | 0 | 0 | 0 | `original: 1` | **left as Remix renders it** |
| face, mouth | 0.60 | 0 | 0 | 0 | | matte, flat; mouth: interior, teeth, tongue |
| lash | 0.85 | 0 | 0 | 0 | | lashes, brows, eyeliner: ink |
| sclera | 0.25 | 0 | 0 | 0 | `emissive: 0.025` | eye white |
| eye | 0.06 | 0 | 0 | 0 | `emissive: 0.04` | iris |
| highlight | 0.50 | 0 | 0 | 0 | `emissive: 0.6` | catchlight mesh (`目光`, `ハイライト`) |
| wet | 0.15 | 0.1 | 0 | 0.2 | | for pins only |

What each key does is in the [tool's README](../tool/README.md#tuning-a-classs-keys). Remix's legacy look, for comparison,
is roughness 0.7 and metallic 0.01.

Cloth and leather normals were raised 1.6 times after an A/B: the extra relief lands on trims, seams and stitching (1.5-3.1
against a noise floor of 1.3), while flat painted fabric has no weave for the AI to find and stays flat at any strength.

**`presets/aggressive.json`** pushes the material classes (cloth 0.55 / normal 2.6, leather 0.20 / 2.0, stockings 0.30,
rubber 0.08, metal 0.12, hair 0.28) and leaves skin and faces alone. Most characters use it.

- **Its AI roughness spread follows the paint's brightness** (2026-10-30, two characters): with cloth 1.2 and leather 1.0,
  dark paint turns glossy (cloth 0.11-0.33 below value 0.35 against 0.61-0.77 above 0.75; dark leather a black mirror), and
  a grey coat read as satin with a red smear. Their presets compress the spread: **cloth 0.65 / rough_ai 0.35 / normal 2.0,
  leather 0.25 / 0.4**, stockings 0.42, painted black ink kept glossy by a region rule. Most characters since then use
  these, with hair 0.38 and a satin metal 0.32. Changing `aggressive.json` itself is the user's decision; earlier models
  were not checked again.

## Why the face and eyes are set this way (close-up, 2026-10-25)

Anime faces are cel art: the goal is to keep the drawing.

- **No AI relief or roughness on the face classes.** They turn painted blush and shading into bumps and oily blotches.
- **Face 0.60.** Glossier, the nose and cheeks get plastic hot spots.
- **Mouth, teeth and tongue as matte as the face.** At 0.12 the tongue mirrors the dark mouth at grazing angles and its pink
  reads as shadow (81 to 43).
- **The eye white emits a little of its own colour.** It is grey in the socket at any roughness (134 at 0.25 and at 0.7);
  emission lifts it from 63-165 to 190-208, just under the cheek's 217.
- **The iris stays mirror-smooth.** At 0.18 the light above veils it white (saturation 0.47 against 0.62); its glow is
  faint, since a stronger one made it pale.
- **The catchlight mesh emits 0.6** and reads as pure white (208 to 254).
- **The emissive map is not blurred at class borders**, and its gutters repeat the island's edge: no rim of glowing skin.

### Scene-adaptive eye emission (C-16, tuned 2026-10-31)

Fixed emission is multiplied by the scene's exposure: it glows beside dimly lit skin in dark maps and loses its lift in
bright ones. For a published emissive map whose classes include `sclera`, `eye` or `highlight`, rpai writes
`float inputs:emissive_adaptive_intensity` beside the unchanged `emissive_intensity`. The runtime then emits
`emissiveColor * emissive_adaptive_intensity * L_adapt`, with the scene's adapted luminance, which exposure roughly cancels
up to its cap. It is a light floor, not a promise of one eye-to-cheek ratio.

- `--emissive-adaptive-intensity R` (also a top-level setting) is a **ratio to the fallback**, not the USD value: the writer
  sets `adaptive = fallback * R`. Default 25; 0 opts out. `--emissive-intensity I` scales both.
- **Derivation.** The emissive map stores `M = C * w / S` (`C` the linear albedo, `w` the class weight, `S` the sheet's
  strongest weight), and the fallback is `F = S * I`, so fixed emission is `C * w * I`. At mid exposure the package's
  `rtx.autoExposure.targetAdaptedYf = 0.18` is the scene's luminance, so `R = 1 / 0.18` would repeat the old level there. The
  default is 4.5 times that: a fallback of 0.6 writes 15, one of 0.04 writes 1.
- **Tuning** (one character on gm_construct, [`eye_white_probe.lua`](../../../tools/qa/eye_white_probe.lua.md),
  [`eye_white_patches.py`](../../../tools/qa/eye_white_patches.py.md)): the eye white's linear luminance over the cheek's:

  | | fixed | R = 1/0.18 | R = 25 |
  | --- | --- | --- | --- |
  | noon | 0.69 | 0.62 | 0.98 |
  | golden hour, the face in shade | 0.52 | 0.61 | 1.38 |
  | dusk | 0.88 | 0.48 | 0.77 |
  | night | 46 | 0.31 | 0.70 |
  | a lamp-lit room | 0.79 | | 1.04 |

  One ratio cannot hold all of them at 1, because the emission follows the frame's average light and the cheek its own; 25
  keeps the worst case smallest ([ADR 0069](../../../docs/decisions/0069-tuned-adaptive-eye-emission.md)). Re-level a pack at
  publish or with [`set_adaptive_emission.py`](../scripts/set_adaptive_emission.py.md) when its eyes differ.
- Other emitters stay fixed, and so does a cached sheet without class information. Older runtimes ignore the input.
  `rtx.adaptiveEmission.enable = False` turns it off.

### The companion's eye whites (for every imported character)

The RTX package gives the eye whites of imported characters a steady brightness by itself
([ADR 0088](../../../docs/decisions/0088-imported-character-eye-whites.md)): it finds eye-white materials by name (白目,
眼白, sclera, ...), only where no mod replaces the atlas's hash. A material the names miss is marked in **Choose eye-white
materials** (RTX Remix tab, Rendering > Eye whites; `nativeloader_eye_white_materials`;
[ADR 0097](../../../docs/decisions/0097-manual-eye-white-materials.md)). So:

- A character with an rpai layer on its face sheet gets rpai's eye emission, not a second one.
- The player's **Eye-white brightness** (`nativeloader_eye_white_brightness`, 0-200 %, default 100) scales every adaptive
  input live, rpai's too. Keep it at 100 for a measurement and record it.
- Make a layer for a face sheet only when the user wants rpai's face standard on that character.

## Why body skin is left to Remix (full-body AABB, 2026-10-25)

Four variants, each shot twice back to back on the neck and collarbones, the abdomen and the arms; repeat noise 0.5-1.0:

| Variant | Change against the original | Painted detail kept (neck / abdomen / arm) |
| --- | --- | --- |
| original Remix | 0 | 100 / 100 / 100 % |
| PBR roughness 0.50 | 1.4-2.2 | 99 / 95 / 97 % |
| and 25 % de-light | 1.8-2.3 | 96 / 88 / 88 % |
| and 50 % de-light | 2.4-2.5 | 94 / 84 / 82 % |

- The AI finds nothing on anime skin sheets: raw roughness 0.70 ± 0.03 and normals under 1.6 degrees on all three models.
- PBR roughness alone could not be told from the original.
- De-lighting softened the rash-like blush that path tracing makes of painted knees, but faded the collarbones, the neck's
  shading and the line below the navel in proportion.
- A first test on the limbs alone had picked the 50 % de-light, and the user rejected it: **skin changes need full-body
  evidence.**
- Skin on a shared sheet gets the legacy look: roughness 0.7, flat, original colours.

### Body skin changes only on request (the user's rule, 2026-10-25)

Skin-class overrides (`original: 0`, roughness, relief), a model's own body normal map, subsurface scattering, de-lighting,
recolouring and skin texels on shared sheets are made and applied only when the user asks. A look tested and not kept
lives in `tool/presets/on_request/`.

**Relief from a model's own normal map** was tested on request and reverted at the user's request. A flattened map rebuilt
by `compose.relief_normals` at strength 12 and roughness 0.55 changed skin by 2.9-7.8 against a noise of 0.4-0.7: kneecaps,
toe pads, the spine groove and the clavicle line read as shape; strength 16 added about a quarter. The first version left a
slit down the sides of the body, where the front and back halves meet; continuing the island's edge outward and fading the
relief over its last 12 texels brought that line back to the original's level. The recipe is kept there as the example.

## Region rules (paint inside one material)

Painted gold turning metal was the strongest visible change of the first characters (17 on an embroidered skirt, against a
floor of 4). The rule that finds most painted gold on cloth: hue 28-58, saturation 0.30-1, value 0.50-1. Champagne gold
needs hue 12-48, saturation 0.12-0.70; silver painted with a blue tint has hue 218-222, saturation 0.10-0.22. Judge colours
on the raw sheet. The keys and their traps: [tool README](../tool/README.md#region-rules-parts-of-a-material).

## Gold and metal type per character (user request, 2026-10-26)

A metal's albedo is its reflectance (F0). Painted anime gold is a mid-tone: 0.17-0.55 on the mesh (median linear luminance
of the metal's texels), where real gold reflects about 0.74 and painted silver 0.73-0.97. At the aggressive 0.12 a polished
surface mirrors one direction of the room, and in a dim room a low-F0 gold reads dark. A satin finish gathers light from a
wider cone and keeps reading as gold. So the type follows the paint and the piece:

| Metal on the mesh | F0 | Type | Roughness |
| --- | --- | --- | --- |
| champagne gold (halo, stars, piping) | 0.34-0.47 | satin, reflectance lifted (`f0` 0.74) | 0.30 |
| yellow gold thread, embroidery and trim | 0.23-0.37 | satin yellow gold | 0.30-0.32 |
| dark bronze brackets and hooks | 0.17-0.20 | satin antique bronze | 0.36 |
| pale brass fittings, bells | 0.31 | satin pale brass | 0.30 |
| rose gold ornaments | 0.32 | satin (the default metal) | 0.28 |
| a small gold brooch | 0.55 | polished jewellery | 0.12 |
| silver headdress, frames, chain, white silver trim | 0.73-0.97 | polished silver | 0.12 |

Satin values keep the AI's roughness variation at 0.5.

**Measured on champagne gold** (bracketed: original, polished 0.12, satin 0.30, original again; 6 views twice; noise
0.5-1.0, drift 1.6-3.3):

| Gold | Polished | Satin | Brightest 10 %, polished / satin |
| --- | --- | --- | --- |
| halo ring | -37 % | -19 % | 223 / 217 |
| torso: piping, brooch, stars | -45 % | -25 % | 183 / 193 |
| choker star and studs | -36 % | -30 % | 160 / 160 |

Satin halves the darkening and keeps the highlights' peaks; tiny studs gain little. Even satin gold stays darker than the
matte original, because a metal has no diffuse light.

**The reflectance lift (`f0`)**, the user's request to stay closer to the original's brightness, the same day:

| Against the original | Satin | f0 0.55 | f0 0.74 |
| --- | --- | --- | --- |
| halo ring | -12 % | -3 % | +4 % |
| choker star and studs | -15 % | -9 % | -5 % |
| piping, brooch, stars | -25 % | -14 % | -10 % |
| distance weighted by pixels | 21.0 % | 10.8 % | **8.2 %** |

0.74, about real gold's reflectance, is closest. Its price: a paler halo (saturation 0.19 against 0.30) and brighter peaks
(242 against 173). On yellow gold of a second character it came out 6-10 % above the original (0.62: 2-5 % above). It is
opt-in: measure a new character's F0 and choose the same way.

## Other decided details

- **Stockings: satin 0.42.** The user chose it over the aggressive 0.30 (wet latex, orange-peel highlights).
- **An artist's maps beat the AI**, whichever way they are named (tool README, "Maps the model or the game ships").
- **A sheet's full resolution** (`"max_size": "source"`) only where it shows: a fishnet whose lines blur at 4096 because the
  legs use small cells of a 11059x8847 sheet. For players with 8 GB cards check these overrides first
  ([Publishing for 8 GB GPUs](../SKILL.md#publishing-for-8-gb-gpus)).
- **UV island borders are padded, never read as relief** (tool README, "How classes reach the texels"): a bug fix, not a
  look.
