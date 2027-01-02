# ADR 0798: Cross-GPU DirectML DINOv2 Surface PBR Engine (Zero PyTorch Dependency, Zero Idle VRAM)

- **Status:** Proposed (2027-01-02)
- **Extends:** [ADR 0673](0673-a-small-network-judges-pictures.md), [ADR 0674](0674-a-second-network-that-knows-weapons-and-props.md)

## Context

The 1.3 MiB CPU RepVGG network (`rtx_surface_net.dat`) runs fast on any CPU, but lacks the semantic capacity to
distinguish fine multi-material character/weapon details or predict lighting-invariant tangent-space normals and POM
height directly. Shipping PyTorch/CUDA is unacceptable in size (~2–4 GiB) and excludes AMD and Intel GPUs.

## Decision

1. **Cross-GPU ONNX Runtime + DirectML bridge (`gpu_pbr/rtx_surface_gpu.dll`):** Build a small MIT-licensed C++20 DLL
   (against official MIT ONNX Runtime C headers vendored in `third_party/onnxruntime/`) that dynamically loads
   `onnxruntime.dll` (~16.5 MB, MIT) and `DirectML.dll` (~17.7 MB, Microsoft binary redistributable) via
   `LoadLibraryExW` with zero hard-link dependency, running on NVIDIA, AMD, and Intel DX12 GPUs.
2. **DINOv2-ViT-B/14-reg + Multi-Scale DPT & High-Res Skip Decoder (`tools/surface_net_v2/`):** Export a self-contained
   FP16 ONNX model (`rtx_surface_gpu.onnx`, 175.5 MiB; total runtime + weights 209.9 MiB, comfortably inside the
   300–600 MB sweet spot) outputting global 18-family logits, 112×112 dense semantic logits, and 224×224 dense
   `[roughness, metallic, normal_sx, normal_sy, height, skin_mask]`.
3. **Zero idle VRAM & graceful CPU fallback:** `surface_gpu.h` probes `rtx_surface_gpu.dll` and `rtx_surface_gpu.onnx`
   on demand (controlled by `rtx_pbr_gpu`, default `1`), releases the `OrtSession` automatically after idle
   (`RtxGpuPbr_ReleaseSession` -> 0 MiB idle VRAM), and falls back transparently to CPU `rtx_surface_net.dat` whenever
   the GPU runtime/weights are absent, disabled, or fail.

## Consequences

- NVIDIA, AMD, and Intel GPU users get DINOv2-grade semantic material segmentation, lighting-invariant normals, POM
  height, and skin protection without PyTorch or persistent VRAM overhead, saving only compact BC5/BC4 DDS outputs.
- Users without the optional GPU weights or on non-DX12 GPUs continue seamlessly on the improved v2 CPU pipeline.
