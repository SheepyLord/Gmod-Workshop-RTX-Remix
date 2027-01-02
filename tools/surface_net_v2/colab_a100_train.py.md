# colab_a100_train.py

End-to-end Google Colab A100 training, distillation, evaluation, and FP16 ONNX export script for Surface PBR v2.

## What it does

- Unpacks local authored PBR shards produced by `pack_colab_data.py` (`rpai_chars.tar`, `gma_chars.tar`, `gma_maps.tar`,
  `wspbr.zip`) and fetches cloud CC0/CC-BY PBR corpora (ambientCG, Poly Haven, MatSynth, Objaverse 1.0 weapons/props).
- Trains **Model B** (`DINOv2-ViT-L/14-reg`, 304M parameters, top 14 blocks unfrozen + 256ch DPT + 448×448 skip head)
  using domain-balanced sampling, multi-material UV atlas composition, overhead-biased Source Engine degradation, and
  strong-PBR losses: high-slope-weighted normal vector L1 + 3D cosine + explicit normal magnitude + per-image RMS
  energy matching + height-to-normal integrability (`-grad(H)` vs GT normal) + weighted metallic/roughness + anime
  skin/face protection. Supports warm-start fine-tuning (`--init-from-dir`, `--ckpt-subdir`, `--export-subdir`,
  `--distill-subdir`, `--lr-mult`) without overwriting prior checkpoints.
- Distills Model B over unlabeled real GMod textures (`corpus256.zip`, `stock256.zip`, `ws256.zip`), then trains
  **Model A** (`DINOv2-ViT-B/14-reg`, all 12 blocks unfrozen + 224ch DPT + 448×448 skip head) jointly on ground truth
  and Model B's teacher targets.
- Auto-checkpoints to Google Drive for seamless resume across disconnects, exports both `*_224.onnx` (drop-in
  compatible with current `rtx_surface_gpu.dll`) and `*_448.onnx` (native 448×448 PBR head) for both Model A and
  Model B, and saves a held-out benchmark JSON plus side-by-side comparison PNG.

## Usage

```bash
python colab_a100_train.py \
  --drive-dir /content/drive/MyDrive/gmod_pbr_v2 \
  --work-dir /content/pbr_work \
  --stages all
```

Multi-GPU DDP (for example on GCP `a3-highgpu-2g`, 2× H100):

```bash
torchrun --standalone --nproc_per_node=2 colab_a100_train.py \
  --drive-dir /var/tmp/pbr_data \
  --work-dir /var/tmp/pbr_work \
  --stages all --steps-b 4500 --steps-a 4500 --batch-b 32 --batch-a 40
```

When `WORLD_SIZE > 1`, rank 0 handles dataset unpack, evaluation, checkpointing, ONNX export, and comparison rendering while distillation cache generation and training shard across all GPUs (with `sqrt(world_size)` LR scaling and `no_sync()` on distillation steps).

Pass `--skip-cloud --steps-b 10 --steps-a 10` for a quick local GPU smoke test.

## Inputs and outputs

- **Inputs:** Packed `.tar`/`.zip` files inside `--drive-dir`, plus optional cloud downloads in `--work-dir`.
- **Outputs:** Checkpoints in `--drive-dir/checkpoints/`, exported FP16 ONNX models (`rtx_surface_gpu_A_vitb_224.onnx`,
  `rtx_surface_gpu_A_vitb_448.onnx`, `rtx_surface_gpu_B_vitl_224.onnx`, `rtx_surface_gpu_B_vitl_448.onnx`),
  `comparison_report.json`, and `comparison_A_vs_B.png` in `--drive-dir/exports/`.

## Side effects and exit codes

- Writes working files under `--work-dir` and checkpoints/exports under `--drive-dir`.
- Exits `0` on success, non-zero on missing inputs or runtime failure.
