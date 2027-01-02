# packages/gpu-pbr

Cross-GPU DirectML DINOv2 AI engine for **Surface Material (PBR) v2**
([ADR 0798](../../docs/decisions/0798-cross-gpu-directml-dinov2-surface-pbr-engine.md)). Runs across NVIDIA, AMD, and
Intel DX12 GPUs via ONNX Runtime + Microsoft DirectML with zero PyTorch dependency, releases its DirectML session on
idle (0 MiB idle VRAM), and falls back transparently to the CPU network (`rtx_surface_net.dat`) if disabled
(`rtx_pbr_gpu 0`) or unavailable.

| File | Size | What | Licence |
|---|---|---|---|
| `bin/rtx_surface_gpu.dll` | 145 KiB | Native C++20 inference bridge compiled from [`gpu_pbr/`](../../gpu_pbr/README.md) | MIT |
| `bin/onnxruntime.dll` | 16.5 MiB | Official `Microsoft.ML.OnnxRuntime.DirectML` 1.24.4 win-x64 runtime | MIT |
| `bin/DirectML.dll` | 17.7 MiB | Official `Microsoft.AI.DirectML` 1.15.4 x64-win redistributable | Microsoft DirectML Software License Terms |
| `bin/rtx_surface_gpu.onnx` | 178.6 MiB | FP16 `dinov2_vitb14_reg` + 4-level DPT + native 448x448 vivid-normal PBR skip decoder (Model A, trained on 21.5k multi-source PBR samples + ViT-L teacher distillation + normal-magnitude/RMS & height-normal fine-tune via [`tools/surface_net_v2/`](../../tools/surface_net_v2/README.md)) | Apache-2.0 (DINOv2 backbone) + CC0 / CC-BY training corpora |
| `bin/rtx-surface-gpu-LICENSE.txt` | — | Combined license texts deployed beside the binaries | MIT / Apache-2.0 / Microsoft DirectML |
| `bin/rtx-surface-gpu-NOTICE.txt` | — | Third-party attributions and provenance notices deployed beside the binaries | — |

All six files deploy to `garrysmod/lua/bin` (`tools/workshop.json`, part `gpu-pbr`) so `gmcl_RTXFixesBinary*_win64.dll`
finds both the bridge DLL and `rtx_surface_gpu.onnx` directly beside itself with zero extra configuration.

## Refreshing binaries

```powershell
python tools\ci\repo_builds.py refresh gpu-pbr/bin/rtx_surface_gpu.dll
python tools\ci\fetch_prebuilt.py --only onnxruntime directml --out out\tmp\gpu-pbr-verified
python tools\inputs.py import gpu-pbr --file out\tmp\gpu-pbr-verified\gpu-pbr\bin\onnxruntime.dll=bin/onnxruntime.dll --file out\tmp\gpu-pbr-verified\gpu-pbr\bin\DirectML.dll=bin/DirectML.dll
```
