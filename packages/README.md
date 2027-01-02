# packages/

Everything the combined RTX package (Workshop item 3829070317) is built from (but the recordings of the part `sounds`), so that this repository
alone builds it ([ADR 0033](../docs/decisions/0033-one-repository-package-inputs-in-git-lfs.md)).
[`tools/workshop.json`](../tools/workshop.json) names the parts; each reads its folder here, unpacked
into `out\inputs\<part>\` by [`tools/inputs.py`](../tools/inputs.py.md).

The repository is public (the user made it so by 2026-11-06): everything here is published with it.

```powershell
git lfs pull                                   # the binaries (a clone without LFS has pointers only)
python tools\inputs.py verify                  # packages\ against the indexes
python tools\build_package.py                  # the RTX package into out\dist (uploads nothing)
tools\workflow.ps1 -Package                    # the same after the Release checks and the loader bundle
```

## How a part is stored

- `packages\<part>\files.json` indexes every file: its path in the part, size, SHA-256, time
  (`mtime_ns`, restored on unpack so the packagers' time-based versions come out the same), how it is
  stored, and `origins`: where each folder came from (the source path, its git origin URL and commit,
  and when it was imported). Places there are placeholders such as `<repo>\out\...` or `<modding>\ipg\...`,
  never a local drive path: the import writes them so and `tools\check_repo.py` refuses an absolute one
  ([inputs.py.md](../tools/inputs.py.md#the-index)).
- **Text files up to 1 MB** (UTF-8, no NUL bytes) are stored as they are: Lua, `.cfg`, `.json`, `.usda`.
  `.gitattributes` keeps them byte for byte (`packages/** -text`).
- **Every other file** is stored as `<name>.xz` (LZMA, preset 6) in Git LFS
  (`packages/**/*.xz filter=lfs`). The index also records the `.xz` file's size and SHA-256, the Git
  LFS oid, so `verify` checks a checkout without the LFS content too.
- **Textures are files here.** The package build packs those of the Remix mods and of the night sky into archives, which the renderer reads
  ([`pack_textures.py`](../tools/pack_textures.py.md), [ADR 0750](../docs/decisions/0750-the-package-carries-its-shaders-and-textures-packed.md)).
- Beside the index a part may hold `README.md`, `LICENSE` (and `licenses\`, the licences of what it
  bundles). They are not part of the package.
- Nothing else belongs in a part folder: `inputs.py verify` (and the tests) report any file the index
  does not list.

## The parts

| Part | What | From (where `inputs.py import` read it) | Licence |
|---|---|---|---|
| `runtime` | The fork's `d3d9.dll`, its dependencies, `usd\`, the Standard sky textures in `atmosphere\`, the Enhanced sky in `numos\`, and the config layers | the fork's build and the runtime-b6 tree | The fork uses MIT and zlib. NVIDIA's DLLs use their SDK licences. Both skies carry credits. NUMOS includes its Apache-2.0 licence, NOTICE, third-party notices and six licence texts. [Runtime part and night-sky credits](runtime/README.md) |
| `reshade` | `ReShade_Setup_6.8.0.exe`, the official setup [`package_reshade.py`](../tools/package_reshade.py.md) takes the add-on from | reshade.me | [third_party/reshade](../third_party/reshade/LICENSE.md) |
| `fixes` | The RTX fixes as their repository lays them out: `garrysmod\garrysmod\addons\*`, `garrysmod\rtx-remix\mods\*`, `garrysmod\garrysmod\data\*`, `garrysmod\garrysmod\cfg\autoexec.cfg` (the session variables), `garrysmod\bin\win64\stdshader_dx6.dll`, `source\debug\addon`; their binary modules in `modules\` | `SheepyLord/garrys-mod-rtx-remixed`; the modules from the classic install's `garrysmod\lua\bin` | GPL-2.0 (`LICENSE`); its add-ons carry their own |
| `emissives` | `emissives.gma`, the Emissives Remix mod as packaged in round 3 | `out\packages\round3` | - |
| `remove-halo` | `Remove_halo\` | `ipg\Remove_halo` | - |
| `model-hotloader` | ([README](model-hotloader/README.md)) `mmd_hotloader\` (the add-on), `overrides\installation.lua` (its install check, from the Vulkan repository; local R21-B policy: game-build findings only in diagnostics, no warning, [ADR 0125](../docs/decisions/0125-hotloader-game-build-findings-are-diagnostics.md)), `bin\` (its natives), `mods\mmdhl_pbr_linlong\` (RTX PBR for Linlong, the character it comes with, [ADR 0231](../docs/decisions/0231-linlongs-rtx-pbr-ships-with-the-model-hotloader.md); its hair evened and its maps stronger, [ADR 0236](../docs/decisions/0236-linlongs-pbr-an-evened-hair-texture-and-stronger-maps.md)) | the classic install's add-on and `lua\bin`; `SheepyLord/Gmod-Model-Hotloader-with-Vulkan`; the user's `linlong-rtx` pack (2026-11-16) | MIT (`LICENSE`), the natives' libraries in `licenses\` |
| `advanced-material-editor` | `!advanced_material_editor\` (without `materials\models\`), `bin\gmcl_advmat_rtx_bridge_win64.dll` | `SheepyLord/-advanced_material_editor`; the classic install's `lua\bin` | - |
| `advanced-bodygroup-tool` | `!advanced_bodygroup_tool\` | `ipg\!advanced_bodygroup_tool` | - |
| `procedural-bodygroup-destruction` | `!gmod_bullet_break_simulator\` | `SheepyLord/-gmod_bullet_break_simulator` | - |
| `character-motion-importer` | `mmd_vmd_npc\` | `SheepyLord/Gmod-Mmd-Motion-Importer` | MIT (`LICENSE`) |
| `fluid` | `bin\gmcl_nlfluid_win64.dll`, which tells the renderer of fire, smoke, steam and explosions; the add-on itself is read from `fluid/addon` ([README](fluid/README.md)) | `out\build\win64-release\fluid\native` (this repository) | MIT |
| `glass` | `bin\gmcl_nlglass_win64.dll`, the broken-glass Jolt module; `materials\nlglass\`, the add-on's tag textures, and `mods\nlglass_rtx\`, its Remix mod ([ADR 0550](../docs/decisions/0550-broken-glass-has-a-look-of-its-own.md)); the add-on itself is read from `glass/addon` ([README](glass/README.md)) | `out\build\win64-release\glass\native` and `tools/glass` (this repository) | MIT; Jolt Physics MIT (`third_party/jolt`) |
| `toolgun-screen` | Dynamic Toolgun Screen 1.3.1, thirteen languages; the companion moves its one settings/tool panel beside Toolgun screen | the user's field add-on, read only ([provenance](toolgun-screen/README.md)) | MIT code; screen artwork credit Valve/Facepunch |
| `blood-overhaul-rtx` | Blood Overhaul resources and derived PBR, eight original and eighteen AI-generated mixer patterns, twelve colour schemes, bounded client impacts | the user's Blood Overhaul RTX project, selected by `prepare_blood.py` ([selection/permission report](blood-overhaul-rtx/README.md)); shipped permission/credit notices indexed as text under `notices/` | MIT owned code/assets; Crunchy resources/derivatives remain the author's, outside MIT; SheepyLord reported permission and requested packaging/publication on 2026-11-06; terms not supplied; AI disclosure |
| `load-accelerator` | `bin\gmcl_nlfsaccel_win64.dll`, `bin\gmsv_nlfsaccel_win64.dll`, the load accelerator's modules; the add-on itself is read from `fs_accel/addon`; not marked `requires_remix`, but it runs in RTX starts only, as the loader hides the combined package's add-ons without RTX ([README](load-accelerator/README.md), [ADR 0140](../docs/decisions/0140-the-load-accelerator.md)) | `out\build\win64-release\fs_accel` (this repository) | MIT |
| `vr` | `bin\gmcl_nlvr_win64.dll` and pinned `bin\openvr_api.dll`; the packager reads the add-on from `vr/addon` and four real input JSON files from `vr/input`, deploying them under `garrysmod/addons/nlvr`. The SDK is loaded by the module only at Start VR ([README](vr/README.md), [ADR 0145](../docs/decisions/0145-vr-in-the-rtx-package.md)). | `out\build\win64-release\vr\native` (this repository); Valve OpenVR v2.15.6, fetched by SHA-256 from `tools/ci/pins.json` | MIT module/add-on; OpenVR BSD-3-Clause (`third_party/openvr/LICENSE`) |
| `audio` | ([README](audio/README.md), [ADR 0690](../docs/decisions/0690-3d-audio-beside-the-games-mixer.md)) `bin\gmcl_nlaudio_win64.dll`, the 3D audio's client module, and the add-on `nlaudio` with the head table (`data_static\nlaudio\heads.dat`, 1.7 MB) and its licence; the Lua is in the companion | `out\build\win64-release\audio\native` (this repository); the table made by [`tools/audio/build_heads.py`](../tools/audio/build_heads.py.md) | MIT module; the table Apache-2.0 (SADIE II, University of York) |
| `hl2-pbr-rtx` | Half-Life 2 PBR RTX at 2K ([README](hl2-pbr-rtx/README.md), [ADR 0269](../docs/decisions/0269-half-life-2-pbr-rtx-at-2k-ships-with-the-rtx-package.md)): `!hl2_pbr_rtx_shipped_2k\`, the Remix mod of the weapons and spawnable items of Half-Life 2 and GMod, every texture at most 2048 (1.03 GB, 644 MB stored) | the user's fork, local branch `claude/hl2-pbr-rtx`: `pack_mod.py --max-side 2048 --folder !hl2_pbr_rtx_shipped_2k` | textures derived from Valve's and Facepunch's, outside MIT (the user's exception to rule 7, ADR 0269); maps made with PBRify (CC0) |
| `sounds` | ([README](sounds/README.md), [ADR 0538](../docs/decisions/0538-the-packages-sounds-are-a-part-of-their-own.md)) `nlsounds\`, the add-on with the package's recordings and one way to ask for them. **The recordings themselves (`*.gma`, 102 MB) are not in git**: `tools\package_sounds.py` takes them from `out\inputs-alive\sounds` | this repository; the recordings made with ElevenLabs for this project | MIT code; the recordings only as part of the package ([SOUNDS-LICENSE.txt](sounds/licenses/SOUNDS-LICENSE.txt)) |
| `delirium-physics` | ([README](delirium-physics/README.md), [ADR 0303](../docs/decisions/0303-active-ragdolls-with-delirium-physics.md), [ADR 0305](../docs/decisions/0305-active-ragdolls-body-shapes-and-get-up.md), [ADR 0307](../docs/decisions/0307-active-ragdolls-walls-weapons-hands-and-varied-reactions.md), [ADR 0310](../docs/decisions/0310-active-ragdolls-a-driven-ragdoll-and-lasting-states.md)) `bin\gmsv_nldelirium_win64.dll`, the engine of the Model Hotloader's Dynamic Active Ragdoll (on by default since [ADR 0578](../docs/decisions/0578-the-dynamic-active-ragdoll-is-on-by-default.md); not loaded while off), with `bin\nldelirium-LICENSE.txt` and `bin\nldelirium-NOTICE.txt`, all three deployed to `garrysmod/lua/bin` | built by `tools\ci\build_delirium.ps1` from this repository's crate `delirium/native` and Delirium Physics at the commit `tools/ci/pins.json` names; `pins.json` records what the stored module was built from | **GPL-3.0-only** (the engine's; `LICENSE`), an aggregate with the rest; the crate's own source MIT |
| `gpu-pbr` | ([README](gpu-pbr/README.md), [ADR 0798](../docs/decisions/0798-cross-gpu-directml-dinov2-surface-pbr-engine.md)) `bin\rtx_surface_gpu.dll`, `bin\onnxruntime.dll`, `bin\DirectML.dll`, `bin\rtx_surface_gpu.onnx`, `bin\rtx-surface-gpu-LICENSE.txt`, and `bin\rtx-surface-gpu-NOTICE.txt`, all six deployed to `garrysmod/lua/bin` for cross-GPU DirectML DINOv2 Surface Material (PBR) v2 inference (NVIDIA, AMD, Intel DX12 GPUs; 0 MiB idle VRAM) | `out\build\win64-release\gpu_pbr` (this repository); `Microsoft.ML.OnnxRuntime.DirectML` 1.24.4 & `Microsoft.AI.DirectML` 1.15.4 NuGet packages pinned in `tools/ci/pins.json`; `rtx_surface_gpu.onnx` exported by [`tools/surface_net_v2/`](../tools/surface_net_v2/README.md) | MIT (`rtx_surface_gpu.dll`, `onnxruntime.dll`), Microsoft DirectML Software License Terms (`DirectML.dll`), Apache-2.0 DINOv2 + CC0 scans (`rtx_surface_gpu.onnx`) |

Only the files a part's package holds are stored, plus the few its packager reads without shipping
them (`autoexec.cfg`; the file `--addon-file` replaces): the add-ons' repositories hold gigabytes of
builds and work trees that never ship.

## Updating a part

A part changes only by an import here, reviewed and committed like code. A commit on `main` publishes
whatever `packages\` holds (AGENTS.md rule 5), so import on a branch, build, and compare first.

The parts are edited here since 2026-10-30. Import only the files that change: never a whole part from its old
repository, and never with `--prune`. In `fixes` that would drop the delivered loader update (`loader\`), the signed
recipes (`recipes\`) and this repository's own modules, and bring back October's Lua.

1. Change the file, or build it:
   - A text file of the part: edit it in place, under `packages\<part>`.
   - A module of the RTX fixes, RTX Water, the debug module or the material editor's bridge:
     [`tools\ci\build_modules.ps1`](../tools/ci/build_modules.ps1.md) builds it into `out\ci\built\<part>`.
   - The runtime: [`runtime\build_runtime.ps1`](../runtime/build_runtime.ps1.md) builds and imports it.
   - This repository's own modules: [`repo_builds.py refresh`](#this-repositorys-own-modules).
   - The delivered loader update, `fixes\loader\`: `python tools\loader_update_release.py import`
     ([how](../tools/loader_update_release.py.md)).
2. Import each changed file by name; the index keeps every other file as it is:

   ```powershell
   # A text file edited in place:
   python tools\inputs.py import fixes --file "packages\fixes\<path>=<path>"
   # A module built by build_modules.ps1:
   python tools\inputs.py import fixes --file "out\ci\built\fixes\modules\<module>.dll=modules/<module>.dll"
   ```

   One import at a time: two at once can lose an index entry.
3. `python tools\inputs.py verify`, `python tools\build_package.py --compare out\workshop\published.json`
   (it tells whether the content changed), then commit `packages\<part>` with what changed and why. After a change
   to a Remix layer (`runtime/layers/*.conf`), also `python -I tools\remix_layer_options.py --tree <patched runtime
   tree>` ([remix_layer_options.py](../tools/remix_layer_options.py.md)): the runtime ignores a key it does not have.

### This repository's own modules

Eight modules are compiled from this repository alone: `fixes\modules\gmsv_nlrtxclient_win64.dll` (from
`loader/client`), `fixes\modules\gmcl_nlengineguard_win64.dll` and `gmsv_nlengineguard_win64.dll` (`engine_guard`),
`glass\bin\gmcl_nlglass_win64.dll` (`glass/native`), `load-accelerator\bin\gmcl_nlfsaccel_win64.dll` and
`gmsv_nlfsaccel_win64.dll` (`fs_accel`), `vr\bin\gmcl_nlvr_win64.dll` (`vr/native`) and `audio\bin\gmcl_nlaudio_win64.dll` (`audio/native`). Their copies here must be
what its sources build now: R20-Q found the client module still the build of
round R4, rejecting R6's configuration, in every local package since R6. Each one's entry in
[`tools/ci/pins.json`](../tools/ci/pins.json) `repository_builds` declares its sources and records the
SHA-256 of the stored copy and of each source when it was built (`packaged`), and
[`tools/check_repo.py`](../tools/check_repo.py.md) fails while a source differs or `files.json` lists
another copy ([ADR 0126](../docs/decisions/0126-a-record-of-what-this-repositorys-modules-were-built-from.md)).
`fluid\bin\gmcl_nlfluid_win64.dll` (`fluid/native`) is one of them, too.
Refresh them with [`tools/ci/repo_builds.py`](../tools/ci/repo_builds.py.md), never `inputs.py import`
alone:

```powershell
python tools\ci\repo_builds.py refresh    # build, check what the build read, compare, import if another image, record
```

It imports (one module per `inputs.py import`) only a build that is another image than the stored copy,
apart from what every link changes; otherwise it records the sources and adds nothing to Git LFS. The check
fails when one of the eight is missing from its part.

The one-time move into this folder (2026-10-30) imported every part whole from the sources above;
the build from here reproduced the published package byte for byte (the same content digest,
[RESEARCH.md](../docs/RESEARCH.md) section 30).

## Size and Git LFS

On 2026-12-21 the parts held 3.55 GB, stored in 1.47 GB (the runtime 1.64 GB in 0.48 GB: LZMA takes
`d3d9.dll` to 14.5 %); `python tools\inputs.py list` prints today's sizes. GitHub Free and Pro include
10 GiB of LFS storage and 10 GiB of downloads a month, and GitHub Actions' downloads count too: a fresh
clone downloads 1.47 GB. An LFS object stays stored once pushed, so a new `d3d9.dll` costs about 93 MB of
the storage for good. The pushed branches and tags held 5.55 GiB of the 10 on that day. The package
workflow caches the LFS objects, so a run downloads only those it has not seen.

## Localized interfaces

[ADR 0038](../docs/decisions/0038-complete-bundled-interface-translations.md) records local translation
changes to the shipped inputs. Existing keyed catalogs stay with their add-ons; newly localized RTX
interfaces call the companion's separate bundled-interface catalog. Changes to the GPL fixes remain
in that part under its existing license. Source repositories outside this checkout are not changed.
