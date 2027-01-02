#pragma once

// MIT License. Native Cross-GPU Surface PBR inference runtime (ONNX Runtime + DirectML).
// Dynamically loads onnxruntime.dll (+ DirectML.dll beside it) so there is zero hard link dependency
// and zero idle VRAM once RtxGpuPbr_ReleaseSession() is called.

#include <cstdint>

#ifdef RTX_SURFACE_GPU_EXPORTS
#define RTX_GPU_API __declspec(dllexport)
#else
#define RTX_GPU_API __declspec(dllimport)
#endif

extern "C" {

constexpr int RTX_GPU_INPUT_SIDE = 448;
constexpr int RTX_GPU_FAMILIES = 18;
constexpr int RTX_GPU_FAM_SIDE = 112;
constexpr int RTX_GPU_PBR_CHANNELS = 6; // [roughness, metallic, sx, sy, height, skin_mask]
constexpr int RTX_GPU_PBR_SIDE = 448;

// Returns the spatial side length (448) written into outPbr6x448x448 by RtxGpuPbr_Infer.
RTX_GPU_API int RtxGpuPbr_GetPbrSide();

// Configures model & runtime directory and probes DirectML availability without permanently holding VRAM.
// Returns 1 on success, 0 on failure (outError optionally receives a diagnostic message).
RTX_GPU_API int RtxGpuPbr_Init(const wchar_t* modelPath,
                               const wchar_t* runtimeDir,
                               char* backendOut,
                               int backendCap,
                               char* errorOut,
                               int errorCap);

// Runs one forward pass on an RGBA8 image (arbitrary width x height; resized internally to 448x448).
// Outputs:
//   outWhole18:       float[18]                 global 18-family logits
//   outFam18x112x112: float[18 * 112 * 112]     spatial 18-family logits (NCHW)
//   outPbr6x448x448:  float[6 * 448 * 448]      [roughness, metallic, sx, sy, height, skin] (NCHW)
//   (Accepts both native 448x448 and legacy 224x224 ONNX PBR heads, upsampling 224->448 transparently.)
// Lazily creates the DirectML OrtSession on demand. Returns 1 on success, 0 on failure.
RTX_GPU_API int RtxGpuPbr_Infer(const uint8_t* rgba,
                                int width,
                                int height,
                                float* outWhole18,
                                float* outFam18x112x112,
                                float* outPbr6x448x448,
                                char* errorOut,
                                int errorCap);

// Destroys the active OrtSession so DirectML releases 100% of GPU weights & scratch VRAM (0 MiB idle).
// The next RtxGpuPbr_Infer call transparently recreates the session.
RTX_GPU_API void RtxGpuPbr_ReleaseSession();

// Releases session, environment, and unloads onnxruntime.dll.
RTX_GPU_API void RtxGpuPbr_Shutdown();

} // extern "C"
