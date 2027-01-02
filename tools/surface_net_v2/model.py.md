# model.py

Defines `SurfaceDinov2Net` for Surface PBR v2 cross-GPU inference.

## Usage

Imported by `train_and_export.py` and `colab_a100_train.py`:

```python
from model import SurfaceDinov2Net
net = SurfaceDinov2Net('dinov2_vitb14_reg', pretrained=True, proj_ch=192, pbr_side=224)
whole, families, pbr = net(image)  # image: [B, 3, 448, 448] float32 in [0, 1]
```

## Inputs and Outputs

- Input `image`: `[B, 3, 448, 448]` RGB tensor in `[0, 1]`.
- Output `whole`: `[B, 18]` global 18-family logits.
- Output `families`: `[B, 18, 112, 112]` spatial 18-family logits.
- Output `pbr`: `[B, 6, pbr_side, pbr_side]` (`224` or `448`) dense maps (`roughness`, `metallic`, DirectX normal `sx`, `sy`, `height`, `skin_mask`).

## Side Effects and Exit Codes

Library module only; downloads DINOv2 weights via `torch.hub` when `pretrained=True` and not cached. No CLI exit codes.
