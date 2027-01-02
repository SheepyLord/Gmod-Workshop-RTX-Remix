# tools/surface_net_v2

Training and FP16 ONNX export pipeline for the Surface PBR v2 cross-GPU AI engine (`DINOv2-ViT-B/14-reg` +
multi-scale DPT & high-resolution skip decoder), executed at runtime via `gpu_pbr/rtx_surface_gpu.dll` on
ONNX Runtime + DirectML (NVIDIA, AMD, and Intel DX12 GPUs).

## Files

- `model.py` ([doc](model.py.md)): `SurfaceDinov2Net` architecture (`dinov2_vitb14_reg` or `dinov2_vitl14_reg` backbone with 4-level DPT pyramid and 224x224 or 448x448 skip stem outputting global 18-family logits, 112x112 spatial family logits, and dense `[roughness, metallic, sx, sy, height, skin_mask]`).
- `dataset.py` ([doc](dataset.py.md)): CC0 PBR scan fetcher (ambientCG + Poly Haven with displacement/height preserved), Remix 45-degree hemispherical octahedral normal decoder (`decode_remix_octahedral_rgb`), optional local Remix authored-mod pair loader, synthetic skin protection generator, and multi-material UV atlas batch compositor with Source Engine lighting/DXT degradation.
- `train_and_export.py` ([doc](train_and_export.py.md)): Local BF16 CUDA training loop with held-out validation and self-contained FP16 ONNX export (`rtx_surface_gpu.onnx`).
- `pack_colab_data.py` ([doc](pack_colab_data.py.md)): Streams and deduplicates local `rpai` character sheets (with recovered UV semantic masks) and Workshop RTX `.gma`/`.usdz` packs into compact `.tar` shards for Colab A100 upload.
- `colab_a100_train.py` ([doc](colab_a100_train.py.md)): Full Colab A100 training, ViT-L -> ViT-B teacher distillation, side-by-side held-out benchmark, and dual-resolution (224 drop-in + 448 full-res) FP16 ONNX export for both Model A and Model B.

## Sources and Licences

- DINOv2 (`facebookresearch/dinov2`): Apache-2.0.
- ambientCG and Poly Haven scans: CC0; MatSynth and Objaverse 1.0 subsets: CC0 / CC-BY.
- Any local Remix mod textures passed via CLI stay strictly in git-ignored `out/` and are never committed.
