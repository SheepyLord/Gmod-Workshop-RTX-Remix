# A flat grey picture on AMD Radeon cards (GitHub issue 45, 2026-12-19)

GitHub issue 45, "Final rendered output turns solid flickering grey after map load (Debug View renders geometry
normally)": an RX 7900 XT with Adrenalin 26.12.1, Windows 11, Garry's Mod's main branch (the diagnostics: game
`2026.12.03 · main`, loader 1.1.0, package `0.0.0-dev.20261218221927+449eb3b9`), the same on the other branches and with
only the RTX item. After a map loads the picture shows the game for a moment, turns black, then one flat colour that
changes as the player moves; the HUD, sound and the Remix menu (Alt+X) work, and the Primitive Index debug view draws
the map and the player cleanly. Switching off denoising, auto exposure, volumetrics and NRC changed nothing. The
decision is [ADR 0428](../decisions/0428-shader-bindings-match-their-layout-on-amd.md).

The issue's only comment, posted 43 seconds after the issue by an account three days old, is not a reply: it tells
players to paste a PowerShell command that downloads and runs a script from a disguised address. It was reported to the
user and not followed; nothing here comes from it.

## What the videos show

The reporter's two videos (gm_construct, 18 s; gm_vvmall, 39 s): one colour over the whole screen, never a picture,
that follows the scene: blue-grey and light blue outdoors, brown in the mall, at times black, with the HUD and the
notices drawn over it. The screenshot shows the Primitive Index view with the Remix developer menu's upscaler section
(Resolution Scale, Sharpness) at the top.

## The cause

On an AMD card DLSS is not available: once NGX reports no support, the runtime switches the upscaler from DLSS to TAA-U
(`rtx_context.cpp`) and denoises with NRD. The fork's standalone RCAS sharpening pass runs after TAA-U (and after DLSS,
DLSS-RR and XeSS) whenever `rtx.sharpening.sharpness` is above 0; the package's classic defaults set 0.5. Its pipeline
layout (`rtx_fork_rcas.cpp`) has a sampled image at binding 0 (`TEXTURE2D(RCAS_INPUT)`) and a sampler at binding 2
(`SAMPLER(RCAS_LINEAR_SAMPLER)`); its shader (`fork_rcas.comp.slang`) declared a combined `Sampler2D` at binding 0
(SPIR-V `OpTypeSampledImage`). Vulkan requires the two to match (VUID-VkComputePipelineCreateInfo-layout-07990).
NVIDIA's driver builds the pipeline anyway, and every test of this project ran on NVIDIA with DLSS Ray Reconstruction;
AMD's driver refuses it. Without a pipeline the dispatch records nothing, but since runtime patch 0123 the post-effect
chain moves on to the image the pass should have written (`advancePostFxColor`), and bloom, tone mapping and the rest
read an image nothing had drawn that frame. Before 0123 the pass's unwritten image was copied over the final output: the
same fault, so Radeon cards had it since the pass came with the fork's FSR 3.1 work (runtime patch 0001).

## Reproduced on this machine's Radeon

This machine has an AMD GPU beside the RTX 5090: the Ryzen 9 9950X3D's integrated Radeon (RDNA 2, two compute units,
Vulkan ray tracing, driver 32.0.21042.62). With a discrete GPU present the runtime skips integrated GPUs, so
`DXVK_FILTER_DEVICE_NAME` alone leaves no adapter; `VK_LOADER_DRIVERS_DISABLE=nv*` in the game's environment hides
NVIDIA's driver from the Vulkan loader, and the runtime renders on the Radeon. A scratch driver
(`out/tmp/issue45_amd.py` of this worktree: `poc_session.py` with loader 1.1.0's DLLs, a local package, the copy put
back after; `--amd`, `--rtx-conf` for a `DXVK_RTX_CONFIG_FILE`, `--lock`) ran:

| Run | Copy | Runtime | Options (through `DXVK_RTX_CONFIG_FILE`) | Result |
|---|---|---|---|---|
| 1 | PoC (public build) | published (0141) | the package's; gm_construct, 1280x720 | `Failed to compile pipeline` / `cs : fork_rcas` at the first traced frames; the device lost at frame 89 |
| 2 | PoC | published | Sharpness 0, `rtx.resolutionScale = 0.5`; 960x540 | no pipeline error; the device lost at frame 89 |
| 3, 4 | dev copy | published | gm_flatgrass, 960x540, scale 0.5, one bounce, no secondary bounces, no volumetrics, importance-sampled indirect light | black with "Compiling shaders (1 remaining)" after 90 s and after 300 s: its ray tracing pipeline never finished |
| **5** | dev copy | **0142** | as 3 but ReSTIR GI, every pass a compute ray query (`rtx.raytraceModePreset = 0`, the three `rtx.renderPass...RaytraceMode = 0`) | **the path-traced picture**: the Enhanced sky's clouds, the ground, the physics gun (5 fps); no pipeline error, no device loss, a normal quit |
| **6** | dev copy | published | as 5 | **the issue**: `fork_rcas` refused, one flat black screen with the HUD over it, the four screenshots alike; a normal quit |
| **7** | dev copy | published | as 5, Sharpness 0 | the path-traced picture around the RTX Remix guide window, no pipeline error: **the workaround** |

The flat colour is whatever the scratch image's memory held: black on this chip, grey, blue, brown or black in the
reporter's videos. Every run quit normally or ended at the device loss, and every copy was put back (the scratch
driver's restoration "clean"; `user.conf`, `client.vdf`, `server.vdf` and the video settings as before).

## The fix

- **Runtime patch 0142** (`8d1051195` on the fork's `claude/issue45-rcas-bindings`): the shader declares a
  `Texture2D<float4> InColorTexture` at `RCAS_INPUT` and a `SamplerState LinearSampler` at `RCAS_LINEAR_SAMPLER`, sampled
  one with the other, as the layout, the dispatch's bindings and the motion blur pass beside it do. Nothing else changes;
  the built `d3d9.dll` is 635,439,104 bytes, SHA-256 `f4f91965...e0e8`, and its `fork_rcas.spv` binds a sampled image at
  0, a storage image at 1 and a sampler at 2.
- **The runtime build checks every shader's bindings.** `tools/runtime_shader_bindings.py` reads each `ManagedShader`
  declaration (`SHADER_SOURCE`, `GET_SHADER_VARIANT`, a file's own wrapper macros such as the G-buffer pass's
  `GBUFFER_..._CASE`, and the variant tables the build generates in `rtx_shaders/*_variants.h`), evaluates the binding
  names from the headers, and compares descriptor set 0 of each compiled `.spv`: 716 declarations of 719 compiled
  shaders, no mismatch on 0001-0142, `fork_rcas` alone on 0001-0141. `runtime/build_runtime.ps1` runs it after
  compiling and stops before anything is installed or imported, locally and in GitHub's package workflow.
- **Tests:** [test_runtime_shader_bindings.py](../../tools/tests/test_runtime_shader_bindings.py.md) (12 tests on
  synthetic SPIR-V and a small source tree: the RCAS mismatch found and the fixed bindings passing, a binding the layout
  leaves out, bindless sets, hit shaders, variants by macro and generated table, expressions, exit codes) and
  [test_runtime_rcas_bindings.py](../../tools/tests/test_runtime_rcas_bindings.py.md) (patch 0142's text).

## Checks

- **NVIDIA** (the PoC, the RTX 5090, gm_flatgrass at 1600x900): the fixed package with the package's settings (DLSS
  Ray Reconstruction, Sharpness 0.5) and with TAA-U forced (`rtx.upscalerType = 3`, the path a Radeon takes), and the
  published package with TAA-U: each draws the path-traced scene (around the first start's RTX Remix guide window), no
  pipeline error, a normal quit. On NVIDIA the old shader worked too; the fix changes which binding the sampler comes
  from, not the image.
- **Windows Defender**: the fixed package `0.0.0-dev.20261219100703+55c14288` (SHA-256 `ef8f9511...3518`) and its 2,461
  unpacked files clean ([`av_check.py`](../../tools/av_check.py.md) `--copy --wait 300 --remove-copies`, run from a copy
  of the tool on K: so its copies stayed off the nearly full H:).
- **The dev branch's copy** (build 27327625): runs 3-7 started the package there on the Radeon, and one start with the RTX 5090 path traced gm_construct with the fixed package (around the first start's guide window): deployed, no pipeline error, no Lua error, a normal quit, the copy put back.
- **The gate** (`tools\test.ps1 -Config Release`): the conventions, CTest 64 of 64, and 2,985 Python tests with one error: `test_poc_parity`'s round trip refused to start with 15 GiB free on H: (it keeps 20 GiB spare); its six tests pass with the module's scratch on K: (a one-off runner).

- **Published** 2026-12-19: pushed to `main` as `0281a4a2`; the push's job uploaded `0.0.0-dev.20261219104744+e0561b44` (content digest `e53be177...`, the tested package's; 3,553,605,830 bytes), and Steam's record of item 3829070317 shows the size, updated 10:48:56 UTC.

## For the reporter

Until the update: Alt+X, the developer menu's upscaling settings, **Sharpness** to 0 (the pass is skipped at 0). With the
update the sharpening runs on Radeon cards as on NVIDIA's. A reply for the issue is drafted in the session; posting it
is the user's call.

## Open

- A post-effect pass whose pipeline fails for another reason still hands an unwritten image on; the chain could keep
  its current image when a pass did not run, which needs the pipeline's state at the dispatch (ADR 0428).
- The integrated Radeon loses its device at the third traced frame on gm_construct with the package's settings, with
  RCAS failing and with it skipped; whether a larger Radeon does too is not known (the reporter's card did not).
- Three compiled shaders have no `ManagedShader` declaration and are not covered by the check.
