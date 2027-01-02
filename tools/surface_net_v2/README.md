# tools/surface_net_v2

Training and FP16 ONNX export pipeline for the Surface PBR v2 cross-GPU AI engine (`DINOv2-ViT-B/14-reg` +
multi-scale DPT & high-resolution skip decoder), executed at runtime via `gpu_pbr/rtx_surface_gpu.dll` on
ONNX Runtime + DirectML (NVIDIA, AMD, and Intel DX12 GPUs).

## Files

- `model.py` ([doc](model.py.md)): `SurfaceDinov2Net` architecture (`dinov2_vitb14_reg` or `dinov2_vitl14_reg` backbone with 4-level DPT pyramid and 224x224 skip stem outputting global 18-family logits, 112x112 spatial family logits, and 224x224 dense `[roughness, metallic, sx, sy, height, skin_mask]`).
- `dataset.py` ([doc](dataset.py.md)): CC0 PBR scan fetcher (ambientCG + Poly Haven with displacement/height preserved), optional local Remix authored-mod pair loader, synthetic skin protection generator, and multi-material UV atlas batch compositor with Source Engine lighting/DXT degradation.
- `train_and_export.py` ([doc](train_and_export.py.md)): BF16 CUDA training loop with held-out validation and self-contained FP16 ONNX export (`rtx_surface_gpu.onnx`).

## Sources and Licences

- DINOv2 (`facebookresearch/dinov2`): Apache-2.0.
- ambientCG and Poly Haven scans: CC0.
- Any local Remix mod textures passed via `--mods-root` stay strictly in git-ignored `out/` and are never committed.
