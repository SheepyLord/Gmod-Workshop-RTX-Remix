"""Surface PBR v2 GPU model: DINOv2-ViT-B/14-reg (or L/14-reg) + Multi-Scale DPT & High-Res Skip Decoder.

Takes an RGB texture tensor [B, 3, 448, 448] in [0, 1] and outputs:
  - whole:    [B, 18]             global 18-family material logits
  - families: [B, 18, 112, 112]   dense per-texel 18-family material logits
  - pbr:      [B, 6, 224, 224]    [roughness (0..1), metallic (0..1), normal_sx (-2.5..2.5),
                                   normal_sy (-2.5..2.5), height (0..1), skin_mask (0..1)]

Exported to FP16 ONNX (~195 MB for ViT-B/14-reg) and executed cross-GPU via ONNX Runtime DirectML.
"""
import math
import torch
import torch.nn as nn
import torch.nn.functional as F

NUM_FAMILIES = 18
INPUT_SIDE = 448
FAM_SIDE = 112
PBR_SIDE = 224


class ConvBlock(nn.Module):
    def __init__(self, c_in, c_out, stride=1):
        super().__init__()
        self.net = nn.Sequential(
            nn.Conv2d(c_in, c_out, 3, stride=stride, padding=1, bias=False),
            nn.GroupNorm(min(8, c_out), c_out),
            nn.GELU(),
            nn.Conv2d(c_out, c_out, 3, padding=1, bias=False),
            nn.GroupNorm(min(8, c_out), c_out),
            nn.GELU(),
        )
        self.skip = nn.Identity() if (c_in == c_out and stride == 1) else nn.Conv2d(c_in, c_out, 1, stride=stride, bias=False)

    def forward(self, x):
        return self.net(x) + self.skip(x)


class HighResStem(nn.Module):
    """Preserves crisp fine texture details (fabric weave, brick mortar, rivets, UV boundaries)
    at 224x224 and 112x112 so ViT 14x14 patch tokens never blur micro-normals or edges."""

    def __init__(self):
        super().__init__()
        self.s1 = ConvBlock(3, 48, stride=2)    # 448 -> 224
        self.s2 = ConvBlock(48, 96, stride=2)   # 224 -> 112
        self.s3 = ConvBlock(96, 128, stride=2)  # 112 -> 56

    def forward(self, x):
        f224 = self.s1(x)
        f112 = self.s2(f224)
        f56 = self.s3(f112)
        return f224, f112, f56


class SurfaceDinov2Net(nn.Module):
    def __init__(self, backbone_name='dinov2_vitb14_reg', pretrained=True):
        super().__init__()
        self.backbone_name = backbone_name
        self.v = torch.hub.load('facebookresearch/dinov2', backbone_name, pretrained=pretrained)
        d = self.v.embed_dim
        n_blocks = len(self.v.blocks)
        # Tap 4 multi-scale depths across the ViT transformer stack
        self.tap_indices = [n_blocks // 4 - 1, n_blocks // 2 - 1, (3 * n_blocks) // 4 - 1, n_blocks - 1]

        self.register_buffer('mu', torch.tensor([0.485, 0.456, 0.406])[None, :, None, None])
        self.register_buffer('sd', torch.tensor([0.229, 0.224, 0.225])[None, :, None, None])

        # Project each tapped ViT layer into a unified 192-channel feature pyramid
        self.proj = nn.ModuleList([nn.Sequential(nn.Conv2d(d, 192, 1, bias=False), nn.GroupNorm(8, 192), nn.GELU()) for _ in range(4)])
        self.fuse32 = ConvBlock(192 * 4, 256)

        self.stem = HighResStem()
        self.up56 = ConvBlock(256 + 128, 192)
        self.up112 = ConvBlock(192 + 96, 128)
        self.up224 = ConvBlock(128 + 48, 96)

        # Output heads
        self.whole_head = nn.Sequential(nn.LayerNorm(d * 2), nn.Dropout(0.15), nn.Linear(d * 2, NUM_FAMILIES))
        self.fam_head = nn.Sequential(nn.Conv2d(128, 96, 3, padding=1), nn.GELU(), nn.Conv2d(96, NUM_FAMILIES, 1))
        self.pbr_head = nn.Sequential(
            nn.Conv2d(96, 64, 3, padding=1), nn.GELU(),
            nn.Conv2d(64, 32, 3, padding=1), nn.GELU(),
            nn.Conv2d(32, 6, 1),
        )

    def _extract_vit(self, x_norm):
        # Standard DINOv2 intermediate layers (returns (patch_tokens, cls_token) per tapped block)
        feats = self.v.get_intermediate_layers(x_norm, n=self.tap_indices, reshape=True, return_class_token=True, norm=True)
        maps = [proj(f[0]) for proj, f in zip(self.proj, feats)]
        last_patch, last_cls = feats[-1]
        return maps, last_patch, last_cls

    def forward(self, image):
        # image: [B, 3, 448, 448] float32 in [0, 1]
        x_norm = (image - self.mu) / self.sd
        maps, last_patch, last_cls = self._extract_vit(x_norm)
        f224, f112, f56 = self.stem(image)

        # Global 18-family material classification
        whole = self.whole_head(torch.cat([last_cls, last_patch.mean(dim=(2, 3))], dim=1))

        # DPT multi-scale feature pyramid fusion: 32 -> 56 -> 112 -> 224
        y32 = self.fuse32(torch.cat(maps, dim=1))
        y56 = self.up56(torch.cat([F.interpolate(y32, size=(56, 56), mode='bilinear', align_corners=False), f56], dim=1))
        y112 = self.up112(torch.cat([F.interpolate(y56, size=(112, 112), mode='bilinear', align_corners=False), f112], dim=1))
        families = self.fam_head(y112)

        y224 = self.up224(torch.cat([F.interpolate(y112, size=(224, 224), mode='bilinear', align_corners=False), f224], dim=1))
        raw = self.pbr_head(y224)
        rough = torch.sigmoid(raw[:, 0:1]) * 0.962 + 0.038  # [0.038, 1.0]
        metal = torch.sigmoid(raw[:, 1:2])                  # [0.0, 1.0]
        normals = torch.tanh(raw[:, 2:4]) * 2.4             # DirectX tangent slopes [-2.4, 2.4]
        height = torch.sigmoid(raw[:, 4:5])                 # [0.0, 1.0]
        skin = torch.sigmoid(raw[:, 5:6])                   # [0.0, 1.0]
        pbr = torch.cat([rough, metal, normals, height, skin], dim=1)
        return whole, families, pbr
