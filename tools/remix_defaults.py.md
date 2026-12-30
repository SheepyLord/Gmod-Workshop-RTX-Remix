# remix_defaults.py

The shipped layer clears captured rtx.playerModelTextures and rtx.playerModelBodyTextures lists
([ADR 0043](../docs/decisions/0043-player-body-viewmodel-and-shadows.md)). Local first-person proxies
receive private categories instead; the primary-space body default is false. Shared arms/player/ragdoll textures stay ordinary world
materials. User config files are only read; the player's own layers still override the shipment.

Merges Remix config files into the single defaults layer a runtime package ships
([ADR 0021](../docs/decisions/0021-remix-defaults-in-one-low-layer.md)).

## Regenerating the shipped layer

The layer in the package is `packages\runtime\layers\classic_remix_defaults.conf`. It was first merged
from the classic install's `dxvk.conf`, `rtx.conf` and `user.conf`; that install no longer exists as
such (`GarrysMod_RTX_c` holds this project's implementation since 2026-10-30, AGENTS.md rule 1), so the
packaged layer is now the record of its values and is regenerated from itself. Then import it, as
every package input is changed ([inputs.py](inputs.py.md)), and compare the package:

```powershell
python tools\remix_defaults.py packages\runtime\layers\classic_remix_defaults.conf --out out\layers\classic_remix_defaults.conf
python tools\inputs.py import runtime --file "out\layers\classic_remix_defaults.conf=layers/classic_remix_defaults.conf"
python tools\inputs.py verify
python -I tools\remix_layer_options.py --tree <patched runtime tree>
python tools\build_package.py --compare out\workshop\published.json
```

**Do not skip the fourth line.** A key the runtime does not declare is ignored, and no test notices: they pin the
layer's bytes without a runtime source. [`remix_layer_options.py`](remix_layer_options.py.md) names such a key. Every
runtime build runs it too, but a layer changed between two runtime builds would be published before the next one.
`<patched runtime tree>` is the worktree `runtime\build_runtime.ps1` builds; nothing has to be compiled.

The runtime part's packager reads the layer from `out\inputs\runtime\layers\`
([`tools/workshop.json`](workshop.json)), as one `--dxvk-conf` of
[`package_runtime.py`](package_runtime.py.md). A regeneration of the unchanged layer is byte for byte
the same (a test checks it), so a value typed into the layer by hand that the generator would set
otherwise fails the tests: change the generator instead.

## Inputs

Config files (`key = value` lines; `#` comments), **weakest first**. With a classic install's
`dxvk.conf`, `rtx.conf` and `user.conf` in that order, the result has the same effective values
that install has at start-up (apart from the pinned options below).

## How values combine

- **An ordinary option:** the later file's value wins.
- **A texture-hash set** (a value made only of `0x...` and `-0x...` hashes, such as
  `rtx.decalTextures`): combined the way Remix combines layers. A later file adds its hashes and
  removes its `-0x...` ones. Net removals are kept as `-0x...` tokens, so they still remove from the
  runtime's built-in lists.
- **Legacy option names** are copied as they are; the runtime migrates them as it would from the
  original files.
- **Pinned options** (`PINNED`) are set whatever the files say, in the place the files had them (or
  at the end):
  - options that depend on the GPU (`GPU_DEPENDENT`): `rtx.frameGenerationType = 0`,
    `rtx.dlfg.enable = False`, `rtx.dlfg.maxInterpolatedFrames = 1`. The classic install's DLSS-G at
    3x crashed RTX 30, RTX 40 and AMD GPUs
    ([ADR 0037](../docs/decisions/0037-frame-generation-off-by-default.md)); the header says so;
  - player categories (`PLAYER_CATEGORIES`): empty `rtx.playerModelTextures` and
    `rtx.playerModelBodyTextures`, `rtx.playerModel.enableInPrimarySpace = False` (ADR 0043);
  - player detection (`PLAYER_DETECTION`): `rtx.playerModel.horizontalDetectionDistance` and
    `rtx.playerModel.verticalDetectionDistance` 1000000, so the RTX fixes' private body and weapon copies stay out of
    the camera's view wherever the runtime measures them (a guard for GitHub issues 39 and 40,
    [ADR 0393](../docs/decisions/0393-the-players-copies-are-the-players-at-any-distance.md));
  - path bounces (`PATH_BOUNCES`): `rtx.pathMinBounces = 1`, `rtx.pathMaxBounces = 12`
    ([ADR 0051](../docs/decisions/0051-path-bounce-defaults.md));
  - Source eyes (`EYES`): `rtx.eye.enable = True` (ADR 0220);
  - the radiance cache (`RADIANCE_CACHE`): `rtx.neuralRadianceCache.learnIrradiance = False`. It learns the light itself, not
    the light divided by what a surface reflects: at see-through texels, such as the tips of a character's hair, that quotient
    has no limit, and the shade around lost its warm light
    ([ADR 0730](../docs/decisions/0730-the-radiance-cache-learns-the-light-itself.md)).
- **Sprites are no decals** (`SPRITES`, ADR 0571): ten pictures that the
  game draws only in the air (the smoke of explosions, muzzles and hits, spray, blood mist, spit, rain) leave every decal list and
  stand in `rtx.particleTextures`, whatever the files say. Remix paints a decal on whatever lies behind it, however far away.
  Each has its Remix hash and its name among the game's materials. A player's own `rtx.conf` or `user.conf` that names one of
  them as a decal still wins.
- **Inert options** (`INERT`) are left out whatever the files say: the 15 options no runtime of this package declares
  ([ADR 0447](../docs/decisions/0447-classic-options-no-runtime-reads.md), R2). The classic install's own runtime
  ignored them too when R2 measured it on 2026-10-29, so they did not shape that picture:
  - from the RTX fixes' stock `dxvk.conf`, written for NVIDIA's Remix: `rtx.autoExposure.evMinValue`, `evMaxValue`,
    `useExposureCompensation` and `exposureWeightCurve0`, `1`, `3` and `4`; `rtx.localtonemap.boostLocalContrast`,
    `exposure`, `exposurePreferenceSigma` and `highlights`; `rtx.tonemap.finalizeWithACES`; `rtx.bloom.sigma` and
    `rtx.bloom.intensity`. The gmod fork replaced that auto exposure, local tonemapper and ACES finish on
    2026-06-21, and NVIDIA that bloom on 2024-06-10;
  - `rtx.occluderTextures`, the sky-occluder category of another branch's nightly runtime. The classic install ran
    one that had it until 2026-10-25, with one texture in the list.

  Kept, a later runtime that declared one of these names again would start using values the classic install no longer
  used. [`remix_layer_options.py`](remix_layer_options.py.md) checks at each runtime build that every key of every
  layer is an option the runtime declares.

## Output

`--out`: a header naming the sources, then one `key = value` line per option, in the order the keys
were first seen. Prints the count per source file.

## Exit codes

0 on success; 1 when an input file is missing.

Tests: [`tests/test_remix_defaults.py`](tests/test_remix_defaults.py.md).
