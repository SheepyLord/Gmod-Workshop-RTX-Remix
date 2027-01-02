# gpu_pbr

MIT-licensed native C++20 inference bridge (`rtx_surface_gpu.dll`) for Surface PBR v2.

Dynamically loads ONNX Runtime (`onnxruntime.dll`) and Microsoft DirectML (`DirectML.dll`) at runtime via
`LoadLibraryExW` so there is no hard link dependency, works across NVIDIA, AMD, and Intel DX12 GPUs, and releases
the `OrtSession` on idle (`RtxGpuPbr_ReleaseSession`) so idle VRAM returns to 0 MiB.

## Source files

- `CMakeLists.txt`: builds `rtx_surface_gpu.dll` and the CTest target `gpu_pbr_test`.
- `rtx_surface_gpu.h`: pure C ABI (`RtxGpuPbr_GetPbrSide`, `RtxGpuPbr_Init`, `RtxGpuPbr_Infer`, `RtxGpuPbr_ReleaseSession`, `RtxGpuPbr_Shutdown`), outputting native 448×448 PBR planes (with transparent 224→448 fallback for legacy models).
- `rtx_surface_gpu.cpp`: dynamic ONNX Runtime + DirectML Execution Provider loader, bilinear RGBA-to-planar-RGB preprocessing, native 448×448 (and 224→448) PBR unpacker, and inference runner.
- `gpu_pbr_test.cpp`: unit and optional live DirectML inference smoke test.
