# 0428. Shader bindings match their pipeline layout, so AMD's driver accepts every pass

- Status: Accepted (2026-12-19)
- Context: GitHub issue 45 (an RX 7900 XT with Adrenalin 26.12.1: after a map's start the picture turns one flat colour,
  while Remix's debug views draw the scene)

## Context

The player's videos show a single colour over the whole screen that follows the scene: blue-grey on gm_construct,
brown in gm_vvmall, black at times, the HUD drawn over it. The Primitive Index debug view drew the map and the player
cleanly; switching off denoising, auto exposure, volumetrics and NRC changed nothing.

On an AMD card DLSS is not available, so the runtime switches the upscaler to TAA-U at the first frame
(`rtx_context.cpp`) and denoises with NRD; every test of this project ran on NVIDIA with DLSS Ray Reconstruction. After
the upscaler, the fork's standalone RCAS sharpening pass (`rtx_fork_rcas.cpp`, `fork_rcas.comp.slang`) runs for DLSS,
DLSS-RR, XeSS and TAA-U whenever `rtx.sharpening.sharpness` is above 0, and the package's classic defaults set it to 0.5.
The pass came with the fork's FSR 3.1 work, in the runtime since patch 0001. Since runtime patch 0123 (`Pass the current
color image between post effects`) it writes the post-effect scratch image and hands it to the passes after it
(`advancePostFxColor`); before, it wrote an intermediate image that was then copied over the final output, the same
fault in another place.

The pass's pipeline layout declares its input as a sampled image at binding 0 (`TEXTURE2D(RCAS_INPUT)`) and the linear
sampler at binding 2 (`SAMPLER(RCAS_LINEAR_SAMPLER)`); its shader declared a combined `Sampler2D` at binding 0. Vulkan
requires a shader resource's descriptor type to match the layout's (VUID-VkComputePipelineCreateInfo-layout-07990).
NVIDIA's driver builds the pipeline anyway. AMD's refuses it: this machine's integrated Radeon (the RTX 5090 hidden
from the game's Vulkan loader with `VK_LOADER_DRIVERS_DISABLE=nv*`) logged `DxvkComputePipeline: Failed to compile
pipeline` / `cs : fork_rcas` at the first traced frames. A dispatch without a pipeline does nothing, but the chain still
moved on to the image the pass should have written, so bloom, tone mapping and the rest read an image nothing had
written that frame. A check of every managed shader's SPIR-V bindings against its C++ list found no other mismatch
among 716 declarations.

## Decision

1. **Runtime patch 0142** declares the RCAS shader's input as a `Texture2D` at `RCAS_INPUT` and a `SamplerState` at
   `RCAS_LINEAR_SAMPLER`, sampled one with the other, as the layout, the dispatch's bindings and the motion blur pass
   beside it already do. The C++ side and the sharpening default stay as they are.
2. **The runtime build refuses a shader whose bindings differ from its layout.** `tools/runtime_shader_bindings.py`
   reads every `ManagedShader` declaration (with `GET_SHADER_VARIANT`, a file's wrapper macros and the build's
   generated variant tables) and the compiled SPIR-V, and `runtime/build_runtime.ps1` stops after compiling, before
   anything is installed or imported, when a descriptor type in set 0 differs or a compute or ray generation shader
   binds what its layout leaves out. GitHub's package workflow builds the runtime with the same script.
3. Until the update reaches a player, setting Sharpness to 0 in the Remix menu (Alt+X) skips the pass and is the
   workaround to give on the issue.

## Consequences

- Radeon cards get the path-traced picture again with the next update, with the same 0.5 sharpening NVIDIA cards
  have; on NVIDIA the pass samples the same texels with the same sampler, through the binding the layout always named.
- Every runtime build, local or on GitHub, fails on this kind of mismatch instead of shipping a pass that AMD's driver
  refuses; the check needs only Python and the built tree. It does not cover a shader AMD's compiler refuses for
  another reason, nor the passes the runtime builds without a `ManagedShader` declaration (three of 719 compiled
  shaders).
- A post-effect pass whose pipeline fails for any other reason still hands an unwritten image on; making the chain keep
  its current image when a pass did not run would need the pipeline's state at the dispatch and is not part of this
  change.
- This machine's integrated Radeon can stand in for an AMD card in a test (`VK_LOADER_DRIVERS_DISABLE=nv*` for the
  game's process), within its limits: two compute units, slow first shader compilation, and on gm_construct with the
  package's settings the device was lost at the third traced frame (also with RCAS skipped), while gm_flatgrass at
  half resolution with one bounce held.
