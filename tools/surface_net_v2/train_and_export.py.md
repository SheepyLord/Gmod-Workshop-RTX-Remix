# train_and_export.py

Trains `SurfaceDinov2Net` (DINOv2-ViT-B/14-reg or L/14-reg + DPT/skip decoder) in BF16 on CUDA and exports a
self-contained FP16 ONNX graph (`rtx_surface_gpu.onnx`) for `gpu_pbr/rtx_surface_gpu.dll` (ONNX Runtime DirectML).

## Usage

```powershell
python tools\surface_net_v2\train_and_export.py `
  --work-dir out\tmp\gpu_train `
  --out-onnx out\tmp\gpu_train\rtx_surface_gpu.onnx `
  --backbone dinov2_vitb14_reg `
  --minutes 8 `
  --batch 16
```

Optional `--mods-root <path>` includes local Remix authored-mod pairs (kept outside git) for domain adaptation.

## Inputs and Outputs

- Inputs: CC0 scans (fetched to `--work-dir/cc0_scans`), optional local Remix mods, and pretrained DINOv2 weights.
- Outputs: `--work-dir/surface_dinov2_best.pt` and `--out-onnx` (FP16 ONNX, ~195 MB for ViT-B/14-reg).

## Side Effects and Exit Codes

Downloads CC0 scans and DINOv2 weights into `--work-dir` / `TORCH_HOME`. Exits `0` on success, non-zero on error.
