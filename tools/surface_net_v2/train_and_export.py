"""Trains the Surface PBR v2 DINOv2-ViT-B/14-reg multi-head DPT network on CUDA (RTX 5090 BF16)
and exports a cross-GPU FP16 ONNX model (~195 MB) compatible with rtx_surface_gpu.dll (ONNX Runtime DirectML).

Usage:
  python tools/surface_net_v2/train_and_export.py \
      --work-dir out/tmp/gpu_train \
      --out-onnx out/tmp/gpu_train/rtx_surface_gpu.onnx \
      --minutes 10 \
      --mods-root "H:/SteamLibrary/steamapps/common/GarrysMod/rtx-remix/mods"
"""
import argparse
import os
import pathlib
import random
import sys
import time

# Allow importing onnx/onnxscript from out/tmp/py_extra if present
_EXTRA = pathlib.Path(__file__).resolve().parents[2] / 'out' / 'tmp' / 'py_extra'
if _EXTRA.is_dir():
    sys.path.insert(0, str(_EXTRA))

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

import dataset
from model import FAM_SIDE, INPUT_SIDE, NUM_FAMILIES, PBR_SIDE, SurfaceDinov2Net


def load_pool(data_dir: pathlib.Path, records: list):
    items = []
    for rec in records:
        p = data_dir / f"{rec['name']}.npy"
        if p.is_file():
            items.append((p, rec))
    return items


def compute_loss(whole_logits, fam_logits, pbr_pred, batch):
    # Downsample ground truth to match head resolutions (112x112 semantic, 224x224 dense PBR)
    fam_gt = F.interpolate(batch['fam_map'].unsqueeze(1).float(), size=(FAM_SIDE, FAM_SIDE), mode='nearest').squeeze(1).long()
    rough_gt = F.interpolate(batch['rough'], size=(PBR_SIDE, PBR_SIDE), mode='area')
    metal_gt = F.interpolate(batch['metal'], size=(PBR_SIDE, PBR_SIDE), mode='area')
    sx_gt = F.interpolate(batch['sx'], size=(PBR_SIDE, PBR_SIDE), mode='area').clamp(-2.4, 2.4)
    sy_gt = F.interpolate(batch['sy'], size=(PBR_SIDE, PBR_SIDE), mode='area').clamp(-2.4, 2.4)
    height_gt = F.interpolate(batch['height'], size=(PBR_SIDE, PBR_SIDE), mode='area')
    skin_gt = F.interpolate(batch['skin'], size=(PBR_SIDE, PBR_SIDE), mode='area')

    has_nor = F.interpolate(batch['has_nor'], size=(PBR_SIDE, PBR_SIDE), mode='nearest')
    has_met = F.interpolate(batch['has_met'], size=(PBR_SIDE, PBR_SIDE), mode='nearest')
    has_hgt = F.interpolate(batch['has_hgt'], size=(PBR_SIDE, PBR_SIDE), mode='nearest')

    # 1. Global + dense semantic classification (ignore unknown fam == -1)
    valid_whole = batch['whole_fam'] >= 0
    loss_whole = F.cross_entropy(whole_logits[valid_whole], batch['whole_fam'][valid_whole]) if valid_whole.any() else whole_logits.sum() * 0.0
    loss_fam = F.cross_entropy(fam_logits, fam_gt, ignore_index=-1) if (fam_gt >= 0).any() else fam_logits.sum() * 0.0

    # 2. Roughness L1 + spatial gradient loss (sharper transitions between glossy/matte sub-regions!)
    pred_r = pbr_pred[:, 0:1]
    loss_rough = F.l1_loss(pred_r, rough_gt) + 0.5 * (
        F.l1_loss(pred_r[:, :, :, 1:] - pred_r[:, :, :, :-1], rough_gt[:, :, :, 1:] - rough_gt[:, :, :, :-1]) +
        F.l1_loss(pred_r[:, :, 1:, :] - pred_r[:, :, :-1, :], rough_gt[:, :, 1:, :] - rough_gt[:, :, :-1, :])
    )

    # 3. Metallic (weighted L1 + BCE so real gold/chrome/gunmetal is crisp and non-metals stay cleanly near 0)
    pred_m = pbr_pred[:, 1:2]
    m_weight = (1.0 + 2.5 * (metal_gt > 0.5).float()) * (0.25 + 0.75 * has_met)
    loss_metal = ((pred_m - metal_gt).abs() * m_weight).mean()

    # 4. DirectX tangent-space normals (masked to samples with measured normal maps)
    pred_sx, pred_sy = pbr_pred[:, 2:3], pbr_pred[:, 3:4]
    nor_denom = has_nor.sum().clamp_min(1.0)
    loss_nor = ((F.smooth_l1_loss(pred_sx, sx_gt, reduction='none', beta=0.15) +
                 F.smooth_l1_loss(pred_sy, sy_gt, reduction='none', beta=0.15)) * has_nor).sum() / nor_denom

    # 5. Normalized height + gradient loss (masked to samples with displacement maps)
    pred_h = pbr_pred[:, 4:5]
    h_denom = has_hgt.sum().clamp_min(1.0)
    loss_hgt = ((pred_h - height_gt).abs() * has_hgt).sum() / h_denom
    loss_hgt_g = (
        ((pred_h[:, :, :, 1:] - pred_h[:, :, :, :-1] - (height_gt[:, :, :, 1:] - height_gt[:, :, :, :-1])).abs() * has_hgt[:, :, :, 1:]).sum() +
        ((pred_h[:, :, 1:, :] - pred_h[:, :, :-1, :] - (height_gt[:, :, 1:, :] - height_gt[:, :, :-1, :])).abs() * has_hgt[:, :, 1:, :]).sum()
    ) / (2.0 * h_denom)

    # 6. Skin / face protection mask
    pred_s = pbr_pred[:, 5:6].clamp(1e-4, 1.0 - 1e-4)
    loss_skin = F.binary_cross_entropy(pred_s, skin_gt)

    total = (0.45 * loss_whole + 0.75 * loss_fam + 2.2 * loss_rough + 2.2 * loss_metal +
             1.4 * loss_nor + 1.0 * (loss_hgt + loss_hgt_g) + 0.8 * loss_skin)
    stats = dict(
        tot=float(total.detach()),
        fam=float(loss_fam.detach()),
        r=float(loss_rough.detach()),
        m=float(loss_metal.detach()),
        n=float(loss_nor.detach()),
        h=float(loss_hgt.detach()),
    )
    return total, stats


class Fp16Wrapper(nn.Module):
    """Accepts float32 [1, 3, 448, 448] from C++ callers, runs DINOv2 + DPT in native FP16 on DirectML
    (2-4x faster & half VRAM/disk size), and casts the 3 small output heads cleanly back to float32."""

    def __init__(self, core: SurfaceDinov2Net):
        super().__init__()
        self.core = core.half()

    def forward(self, image):
        whole, families, pbr = self.core(image.half())
        return whole.float(), families.float(), pbr.float()


def _bake_dinov2_pos_embed(net: SurfaceDinov2Net):
    """Pre-interpolates DINOv2's patch positional embedding to the fixed 448x448 (32x32 patch) grid
    so ONNX export never emits aten::_upsample_bicubic2d_aa and DirectML avoids runtime interpolation."""
    v = net.v
    with torch.no_grad():
        grid = INPUT_SIDE // v.patch_size  # 448 // 14 = 32
        dummy_x = torch.zeros(1, grid * grid + 1, v.embed_dim, dtype=v.pos_embed.dtype, device=v.pos_embed.device)
        baked = v.interpolate_pos_encoding(dummy_x, INPUT_SIDE, INPUT_SIDE)
        v.pos_embed = nn.Parameter(baked.clone(), requires_grad=False)


def export_fp16_onnx(net: SurfaceDinov2Net, out_onnx: pathlib.Path):
    out_onnx.parent.mkdir(parents=True, exist_ok=True)
    net.eval().cpu()
    _bake_dinov2_pos_embed(net)
    wrapped = Fp16Wrapper(net).eval()
    dummy = torch.rand(1, 3, INPUT_SIDE, INPUT_SIDE, dtype=torch.float32)
    print(f'[export] Exporting FP16 ONNX to {out_onnx}...', flush=True)
    t0 = time.time()
    torch.onnx.export(
        wrapped,
        (dummy,),
        str(out_onnx),
        input_names=['image'],
        output_names=['whole', 'families', 'pbr'],
        opset_version=17,
        do_constant_folding=True,
        dynamo=False,
    )
    # Consolidate external data if any was created, keeping one clean self-contained .onnx file (< 2 GB)
    import onnx
    model = onnx.load(str(out_onnx), load_external_data=True)
    onnx.save_model(model, str(out_onnx), save_as_external_data=False)
    for ext in out_onnx.parent.glob(out_onnx.name + '_*'):
        ext.unlink(missing_ok=True)
    sz_mb = out_onnx.stat().st_size / (1024 * 1024)
    print(f'[export] Done in {time.time() - t0:.1f}s -> {out_onnx.name}: {sz_mb:.1f} MB', flush=True)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--work-dir', required=True)
    ap.add_argument('--out-onnx', required=True)
    ap.add_argument('--backbone', default='dinov2_vitb14_reg')
    ap.add_argument('--minutes', type=float, default=8.0)
    ap.add_argument('--batch', type=int, default=16)
    ap.add_argument('--max-per-family', type=int, default=65)
    ap.add_argument('--mods-root', default='')
    ap.add_argument('--export-only', default='', help='Export FP16 ONNX directly from a saved .pt checkpoint')
    ap.add_argument('--seed', type=int, default=42)
    args = ap.parse_args()

    if args.export_only:
        ck = torch.load(args.export_only, map_location='cpu', weights_only=False)
        net = SurfaceDinov2Net(ck.get('backbone', args.backbone), pretrained=False)
        net.load_state_dict(ck['state_dict'])
        export_fp16_onnx(net, pathlib.Path(args.out_onnx))
        return

    work = pathlib.Path(args.work_dir)
    cc0_dir = work / 'cc0_scans'
    mod_dir = work / 'local_mods'
    cc0_recs = dataset.fetch_cc0_scans(cc0_dir, max_per_family=args.max_per_family, workers=16)
    mod_recs = dataset.collect_local_remix_pairs(pathlib.Path(args.mods_root), mod_dir, max_pairs=600) if args.mods_root else []

    cc0_pool = load_pool(cc0_dir, cc0_recs)
    mod_pool = load_pool(mod_dir, mod_recs)
    all_pool = cc0_pool + mod_pool
    assert len(all_pool) >= 40, f'Not enough training samples found ({len(all_pool)})'

    rng = random.Random(args.seed)
    rng.shuffle(all_pool)
    n_val = max(24, len(all_pool) // 10)
    val_pool = all_pool[:n_val]
    train_pool = all_pool[n_val:]
    print(f'[train] Total pool: {len(all_pool)} (cc0={len(cc0_pool)}, local_mods={len(mod_pool)}) | train={len(train_pool)}, val={len(val_pool)}', flush=True)

    # Preload into RAM for blazing-fast RTX 5090 saturation (~0.6 MB per sample -> ~600 MB RAM)
    def preload(pool):
        loaded = []
        for p, rec in pool:
            loaded.append((np.load(p), rec))
        return loaded

    train_mem = preload(train_pool)
    val_mem = preload(val_pool)

    device = torch.device('cuda' if torch.cuda.is_available() else 'cpu')
    dtype = torch.bfloat16 if (device.type == 'cuda' and torch.cuda.get_device_capability()[0] >= 8) else torch.float16
    print(f'[train] Loading {args.backbone} on {device} ({dtype})...', flush=True)
    net = SurfaceDinov2Net(args.backbone, pretrained=True).to(device)

    # Fine-tune top 4 ViT blocks + full DPT/skip/heads
    for p in net.v.parameters():
        p.requires_grad = False
    n_blocks = len(net.v.blocks)
    vit_tune = [p for b in net.v.blocks[n_blocks - 4:] for p in b.parameters()] + list(net.v.norm.parameters())
    for p in vit_tune:
        p.requires_grad = True
    head_params = [p for n, p in net.named_parameters() if not n.startswith('v.') and p.requires_grad]

    opt = torch.optim.AdamW([
        dict(params=vit_tune, lr=3e-5, base=3e-5),
        dict(params=head_params, lr=5e-4, base=5e-4),
    ], weight_decay=0.02)

    def sample_batch(pool, B, allow_skin=True):
        imgs, fams, flags = [], [], []
        for _ in range(B):
            if allow_skin and rng.random() < 0.06:
                imgs.append(dataset.synthesize_skin_patch(rng))
                fams.append(dataset.ID['skin'])
                flags.append((1.0, 1.0, 1.0))
            else:
                arr, rec = rng.choice(pool)
                imgs.append(arr)
                fams.append(rec.get('fam', -1))
                flags.append((
                    1.0 if rec.get('has_nor', False) else 0.0,
                    1.0 if rec.get('has_metal', False) else 0.0,
                    1.0 if rec.get('has_height', False) else 0.0,
                ))
        return dataset.make_atlas_batch(imgs, fams, flags, device, rng)

    @torch.no_grad()
    def evaluate():
        net.eval()
        r_errs, m_errs, n_errs, fam_ok, fam_tot = [], [], [], 0, 0
        eval_rng = random.Random(12345)
        for i in range(0, len(val_mem), args.batch):
            chunk = val_mem[i:i + args.batch]
            imgs = [c[0] for c in chunk]
            fams = [c[1].get('fam', -1) for c in chunk]
            flags = [(1.0 if c[1].get('has_nor') else 0.0, 1.0 if c[1].get('has_metal') else 0.0, 1.0 if c[1].get('has_height') else 0.0) for c in chunk]
            batch = dataset.make_atlas_batch(imgs, fams, flags, device, eval_rng)
            with torch.amp.autocast('cuda', dtype=dtype, enabled=device.type == 'cuda'):
                w_l, f_l, pbr = net(batch['image'])
            pbr = pbr.float()
            r_gt = F.interpolate(batch['rough'], size=(PBR_SIDE, PBR_SIDE), mode='area')
            m_gt = F.interpolate(batch['metal'], size=(PBR_SIDE, PBR_SIDE), mode='area')
            sx_gt = F.interpolate(batch['sx'], size=(PBR_SIDE, PBR_SIDE), mode='area').clamp(-2.4, 2.4)
            sy_gt = F.interpolate(batch['sy'], size=(PBR_SIDE, PBR_SIDE), mode='area').clamp(-2.4, 2.4)
            r_errs.append((pbr[:, 0:1] - r_gt).abs().mean().item())
            m_errs.append((pbr[:, 1:2] - m_gt).abs().mean().item())
            n_errs.append(((pbr[:, 2:3] - sx_gt).abs() + (pbr[:, 3:4] - sy_gt).abs()).mean().item() * 0.5)
            valid = batch['whole_fam'] >= 0
            if valid.any():
                fam_ok += int((w_l[valid].argmax(1) == batch['whole_fam'][valid]).sum())
                fam_tot += int(valid.sum())
        net.train()
        return dict(
            val_acc=fam_ok / max(fam_tot, 1),
            val_rough=float(np.mean(r_errs)),
            val_metal=float(np.mean(m_errs)),
            val_normal=float(np.mean(n_errs)),
        )

    t0 = time.time()
    step = 0
    best_score = 1e9
    best_sd = None
    last_log = t0
    net.train()
    while True:
        elapsed = (time.time() - t0) / 60.0
        if elapsed >= args.minutes and step >= 200:
            break
        progress = min(1.0, elapsed / max(args.minutes, 0.1))
        for pg in opt.param_groups:
            warm = min(1.0, (step + 1) / 40.0)
            pg['lr'] = pg['base'] * warm * (0.5 + 0.5 * np.cos(np.pi * progress)) + 1e-6

        batch = sample_batch(train_mem, args.batch)
        opt.zero_grad(set_to_none=True)
        with torch.amp.autocast('cuda', dtype=dtype, enabled=device.type == 'cuda'):
            w_l, f_l, pbr = net(batch['image'])
        loss, st = compute_loss(w_l.float(), f_l.float(), pbr.float(), batch)
        loss.backward()
        torch.nn.utils.clip_grad_norm_(net.parameters(), 2.0)
        opt.step()
        step += 1

        now = time.time()
        if step == 1 or step % 80 == 0 or (now - last_log) >= 35.0:
            ev = evaluate()
            score = ev['val_rough'] + ev['val_metal'] + 0.5 * ev['val_normal'] - 0.15 * ev['val_acc']
            if score < best_score:
                best_score = score
                best_sd = {k: v.detach().cpu().clone() for k, v in net.state_dict().items()}
            print(f"[step {step:4d} | {elapsed:4.1f}m] train(tot={st['tot']:.3f} fam={st['fam']:.2f} r={st['r']:.3f} m={st['m']:.3f} n={st['n']:.3f} h={st['h']:.3f}) "
                  f"| val(acc={ev['val_acc']:.2f} r_mae={ev['val_rough']:.3f} m_mae={ev['val_metal']:.3f} n_mae={ev['val_normal']:.3f})", flush=True)
            last_log = now

    if best_sd is not None:
        net.load_state_dict(best_sd)
    final_ev = evaluate()
    print(f"[train] Finished {step} steps in {(time.time() - t0) / 60:.1f}m | FINAL val: {final_ev}", flush=True)

    ckpt_path = work / 'surface_dinov2_best.pt'
    torch.save({'backbone': args.backbone, 'state_dict': net.state_dict(), 'val': final_ev}, ckpt_path)
    export_fp16_onnx(net, pathlib.Path(args.out_onnx))


if __name__ == '__main__':
    main()
