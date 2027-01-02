"""Dataset loader & CC0 PBR fetcher for Surface PBR v2 (DINOv2 multi-head training).

Supports two complementary sources (both kept outside git in out/tmp/):
  1. CC0 physically measured PBR scans (ambientCG + Poly Haven) with 8 channels:
     RGB albedo (3), DirectX normal slopes dx/dy (2), roughness (1), metallic (1), displacement/height (1)
     plus exact 18-family ground-truth semantic labels.
  2. Optional local authored Remix PBR mods (diffuse + octahedral BC5 normal + BC4 roughness +
     BC4/constant metallic + BC4 height) for domain adaptation to Source Engine maps, weapons,
     and anime character multi-material sheets.

Generates synthetic multi-material UV atlases (mixing metal/leather/cloth/stone/skin patches)
and realistic Source Engine lighting/DXT degradation so the DINOv2 model generalizes sharply
to both tiling world textures and bump-less multi-material character/weapon sheets.
"""
import concurrent.futures as cf
import io
import json
import math
import os
import pathlib
import random
import re
import sys
import time
import urllib.request
import zipfile

import numpy as np
import torch
import torch.nn.functional as F
from PIL import Image

# Reuse exact 18-family taxonomy and rules from tools/surface_net/common.py
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / 'surface_net'))
import common  # noqa: E402

FAM = common.FAM
ID = common.ID
K = common.K

S = 448
UA = {'User-Agent': 'gmod-rtx-surface-pbr-v2/1.0'}


def _get(url, as_json=False, tries=3):
    for k in range(tries):
        try:
            req = urllib.request.Request(url, headers=UA)
            with urllib.request.urlopen(req, timeout=45) as resp:
                if resp.status == 200:
                    data = resp.read()
                    return json.loads(data.decode('utf-8')) if as_json else data
        except Exception:
            pass
        time.sleep(1.0 * (k + 1))
    return None


def _load_img(raw, mode):
    return np.asarray(Image.open(io.BytesIO(raw)).convert(mode).resize((S, S), Image.BOX), np.float32)


def _pack_scan(out_dir, name, fam_id, col, nor, rough, metal, height, gl=False):
    # 8 channels uint8: [R, G, B, sx, sy, rough, metal, height]
    o = np.zeros((S, S, 8), np.uint8)
    o[..., :3] = np.clip(col + 0.5, 0, 255)
    if nor is not None:
        n = nor / 127.5 - 1.0
        z = np.maximum(n[..., 2], 0.15)
        sx = n[..., 0] / z
        sy = (-n[..., 1] if gl else n[..., 1]) / z
        o[..., 3] = np.clip(sx * 42.5 + 127.5, 0, 255)
        o[..., 4] = np.clip(sy * 42.5 + 127.5, 0, 255)
    else:
        o[..., 3:5] = 127
    o[..., 5] = np.clip(rough + 0.5, 0, 255) if rough is not None else 178
    o[..., 6] = np.clip(metal + 0.5, 0, 255) if metal is not None else 0
    if height is not None:
        h_lo, h_hi = float(np.percentile(height, 2)), float(np.percentile(height, 98))
        if h_hi - h_lo > 2.0:
            height = np.clip((height - h_lo) / (h_hi - h_lo) * 255.0, 0, 255)
        o[..., 7] = np.clip(height + 0.5, 0, 255)
    else:
        o[..., 7] = 128
    safe = re.sub(r'\W', '_', name)
    np.save(out_dir / f'{safe}.npy', o)
    return dict(
        name=safe,
        fam=fam_id,
        has_nor=nor is not None,
        has_metal=metal is not None,
        has_height=height is not None,
    )


def _fetch_acg(out_dir, asset):
    try:
        fam_name = common.fam_scan(asset['assetId'], asset.get('displayCategory') or '')
        if fam_name is None:
            return None
        d = asset['downloadFolders']['default']['downloadFiletypeCategories']['zip']['downloads']
        found = [x for x in d if x['attribute'] == '1K-JPG'] or [x for x in d if x['attribute'].startswith('1K')]
        if not found:
            return None
        raw = _get(found[0].get('fullDownloadPath') or found[0]['downloadLink'])
        if not raw:
            return None
        z = zipfile.ZipFile(io.BytesIO(raw))
        files = {re.sub(r'.*_', '', n.rsplit('.', 1)[0]).lower(): n for n in z.namelist() if n.lower().endswith(('.jpg', '.png'))}
        if 'color' not in files or 'roughness' not in files:
            return None
        nor_key = 'normaldx' if 'normaldx' in files else ('normalgl' if 'normalgl' in files else None)
        disp_key = 'displacement' if 'displacement' in files else ('height' if 'height' in files else None)
        return _pack_scan(
            out_dir,
            'acg_' + asset['assetId'],
            ID[fam_name],
            _load_img(z.read(files['color']), 'RGB'),
            _load_img(z.read(files[nor_key]), 'RGB') if nor_key else None,
            _load_img(z.read(files['roughness']), 'L'),
            _load_img(z.read(files['metalness']), 'L') if 'metalness' in files else None,
            _load_img(z.read(files[disp_key]), 'L') if disp_key else None,
            gl=(nor_key == 'normalgl'),
        )
    except Exception:
        return None


def _fetch_ph(out_dir, item):
    asset_id, info = item
    try:
        cat = '|'.join(info.get('categories', []) + info.get('tags', [])[:10])
        fam_name = common.fam_scan(asset_id, cat)
        if fam_name is None:
            return None
        f = _get('https://api.polyhaven.com/files/' + asset_id, as_json=True)
        if not f:
            return None
        low = {k.lower(): v for k, v in f.items()}

        def pick(*keys):
            for k in keys:
                v = low.get(k)
                if v and '1k' in v:
                    e = v['1k'].get('jpg') or v['1k'].get('png')
                    if e and e.get('url'):
                        return e['url']
            return None

        c_u = pick('diffuse', 'diff', 'col_01', 'color')
        r_u = pick('rough', 'roughness')
        arm_u = pick('arm')
        n_dx = pick('nor_dx')
        n_gl = pick('nor_gl')
        m_u = pick('metal', 'metallic', 'metalness')
        h_u = pick('disp', 'displacement', 'height')
        if not c_u or not (r_u or arm_u):
            return None
        c_raw = _get(c_u)
        if not c_raw:
            return None
        r_arr = _load_img(_get(r_u), 'L') if r_u else None
        m_arr = _load_img(_get(m_u), 'L') if m_u else None
        if (r_arr is None or m_arr is None) and arm_u:
            arm_raw = _get(arm_u)
            if arm_raw:
                arm = _load_img(arm_raw, 'RGB')
                if r_arr is None:
                    r_arr = arm[..., 1]
                if m_arr is None:
                    m_arr = arm[..., 2]
        n_raw = _get(n_dx or n_gl) if (n_dx or n_gl) else None
        h_raw = _get(h_u) if h_u else None
        return _pack_scan(
            out_dir,
            'ph_' + asset_id,
            ID[fam_name],
            _load_img(c_raw, 'RGB'),
            _load_img(n_raw, 'RGB') if n_raw else None,
            r_arr,
            m_arr,
            _load_img(h_raw, 'L') if h_raw else None,
            gl=(n_dx is None),
        )
    except Exception:
        return None


def fetch_cc0_scans(out_dir: pathlib.Path, max_per_family: int = 80, workers: int = 16):
    """Downloads a balanced CC0 PBR dataset (ambientCG + Poly Haven) with normal, roughness, metal & height."""
    out_dir.mkdir(parents=True, exist_ok=True)
    idx_path = out_dir / 'index.json'
    if idx_path.is_file():
        existing = json.loads(idx_path.read_text(encoding='utf-8'))
        if len(existing) >= 200:
            print(f'[dataset] Reusing {len(existing)} cached CC0 scans in {out_dir}', flush=True)
            return existing

    print('[dataset] Querying ambientCG + Poly Haven CC0 catalogs...', flush=True)
    acg_assets = []
    while True:
        j = _get(f'https://ambientcg.com/api/v2/full_json?type=Material&sort=Alphabet&limit=100&offset={len(acg_assets)}'
                 '&include=downloadData,displayData,tagData', as_json=True)
        if not j or not j.get('foundAssets'):
            break
        acg_assets += j['foundAssets']
        if len(j['foundAssets']) < 100:
            break
    ph_tex = _get('https://api.polyhaven.com/assets?type=textures', as_json=True) or {}

    # Stratify by family so every material class (metal, leather, fabric, wood, brick, tile, marble, etc.) is balanced!
    by_fam = {f: [] for f in FAM}
    for a in acg_assets:
        fn = common.fam_scan(a['assetId'], a.get('displayCategory') or '')
        if fn in by_fam:
            by_fam[fn].append(('acg', a))
    for k, info in ph_tex.items():
        cat = '|'.join(info.get('categories', []) + info.get('tags', [])[:10])
        fn = common.fam_scan(k, cat)
        if fn in by_fam:
            by_fam[fn].append(('ph', (k, info)))

    rng = random.Random(42)
    jobs = []
    for fn, items in by_fam.items():
        rng.shuffle(items)
        jobs.extend(items[:max_per_family])
    rng.shuffle(jobs)
    print(f'[dataset] Downloading {len(jobs)} balanced CC0 PBR scans with {workers} threads...', flush=True)

    results = []
    t0 = time.time()
    with cf.ThreadPoolExecutor(workers) as ex:
        futs = [ex.submit(_fetch_acg if kind == 'acg' else _fetch_ph, out_dir, payload) for kind, payload in jobs]
        for i, fut in enumerate(cf.as_completed(futs), 1):
            res = fut.result()
            if res:
                results.append(res)
            if i % 100 == 0 or i == len(futs):
                print(f'  fetched {len(results)}/{i} ({len(futs)} total) in {time.time() - t0:.1f}s', flush=True)

    idx_path.write_text(json.dumps(results, indent=1), encoding='utf-8')
    return results


def decode_remix_octahedral_rgb(arr_01: np.ndarray, min_z: float = 0.14):
    """Decodes Remix's 45-degree rotated hemispherical octahedral encoding (RG in [0, 1])
    into DirectX tangent-space slopes (sx, sy).

    Matches Remix's OctahedralConverter / surface_dds.h / rpai/compose.py:
      encode: k = 0.5 / (1 + |sx| + |sy|); u = (sx + sy)*k + 0.5; v = (sx - sy)*k + 0.5
      decode: du = 2*u - 1 = ox + oy; dv = 2*v - 1 = ox - oy
              ox = 0.5*(du + dv); oy = 0.5*(du - dv); oz = max(1 - |ox| - |oy|, min_z)
              sx = ox / oz; sy = oy / oz
    """
    du = arr_01[..., 0] * 2.0 - 1.0
    dv = arr_01[..., 1] * 2.0 - 1.0
    ox = 0.5 * (du + dv)
    oy = 0.5 * (du - dv)
    oz = np.maximum(1.0 - np.abs(ox) - np.abs(oy), min_z)
    return np.clip(ox / oz, -2.5, 2.5), np.clip(oy / oz, -2.5, 2.5)


def _decode_octahedral_dds(path: pathlib.Path):
    """Decodes Remix octahedral BC5 normal DDS into DirectX tangent-space slopes (sx, sy)."""
    im = Image.open(path).convert('RGB').resize((S, S), Image.BOX)
    arr = np.asarray(im, np.float32) / 255.0
    return decode_remix_octahedral_rgb(arr)


def _guess_mod_family(name: str):
    low = name.lower()
    if any(k in low for k in ('face', 'skin', 'head', 'eye', 'mouth', 'body_skin', 'cheek')):
        return ID['skin']
    if any(k in low for k in ('hair',)):
        return ID['other']
    fn = common.fam_scan(low, low)
    if fn:
        return ID[fn]
    if any(k in low for k in ('cloth', 'dress', 'coat', 'shirt', 'skirt', 'sleeve', 'sock', 'stocking', 'glove', 'pants', 'jacket')):
        return ID['fabric']
    if any(k in low for k in ('gun', 'rifle', 'pistol', 'weapon', 'blade', 'sword', 'armor', 'armour', 'buckle', 'ring', 'gold', 'silver')):
        return ID['metal']
    if any(k in low for k in ('boot', 'shoe', 'belt', 'strap', 'bag')):
        return ID['leather']
    return -1  # Unknown family: supervise PBR channels only (no semantic CE loss)


def collect_local_remix_pairs(mods_root: pathlib.Path, out_dir: pathlib.Path, max_pairs: int = 800):
    """Extracts paired (albedo, normal, roughness, metallic, height) from local Remix mods on disk
    into out_dir (git-ignored) for domain adaptation to GMod maps and anime characters."""
    out_dir.mkdir(parents=True, exist_ok=True)
    idx_path = out_dir / 'index.json'
    if idx_path.is_file():
        existing = json.loads(idx_path.read_text(encoding='utf-8'))
        if len(existing) >= 40:
            print(f'[dataset] Reusing {len(existing)} local Remix pairs in {out_dir}', flush=True)
            return existing
    if not mods_root.is_dir():
        return []

    records = []
    seen_albedo = set()
    for mod_dir in sorted(mods_root.iterdir()):
        if not mod_dir.is_dir() or mod_dir.name.startswith('~') or mod_dir.name in ('base_mod', 'nativeloader_ui', 'rtx_water', 'Emissives'):
            continue
        for usda in mod_dir.rglob('*.usda'):
            try:
                txt = usda.read_text(encoding='utf-8', errors='ignore')
            except Exception:
                continue
            for block in txt.split('over "mat_')[1:]:
                assets = dict(re.findall(r'asset inputs:(\w+)\s*=\s*@([^@]+)@', block))
                floats = dict(re.findall(r'float inputs:(\w+)\s*=\s*([0-9.\-]+)', block))
                if 'diffuse_texture' not in assets:
                    continue
                if 'normalmap_texture' not in assets and 'reflectionroughness_texture' not in assets:
                    continue
                alb_p = (usda.parent / assets['diffuse_texture']).resolve()
                if not alb_p.is_file() or str(alb_p) in seen_albedo:
                    continue
                seen_albedo.add(str(alb_p))
                try:
                    col = np.asarray(Image.open(alb_p).convert('RGB').resize((S, S), Image.BOX), np.float32)
                    nor_sx, nor_sy = None, None
                    if 'normalmap_texture' in assets:
                        np_p = (usda.parent / assets['normalmap_texture']).resolve()
                        if np_p.is_file():
                            nor_sx, nor_sy = _decode_octahedral_dds(np_p)
                    rough = None
                    if 'reflectionroughness_texture' in assets:
                        rp_p = (usda.parent / assets['reflectionroughness_texture']).resolve()
                        if rp_p.is_file():
                            rough = np.asarray(Image.open(rp_p).convert('L').resize((S, S), Image.BOX), np.float32)
                    elif 'reflection_roughness_constant' in floats:
                        rough = np.full((S, S), float(floats['reflection_roughness_constant']) * 255.0, np.float32)
                    metal = None
                    if 'metallic_texture' in assets:
                        mp_p = (usda.parent / assets['metallic_texture']).resolve()
                        if mp_p.is_file():
                            metal = np.asarray(Image.open(mp_p).convert('L').resize((S, S), Image.BOX), np.float32)
                    elif 'metallic_constant' in floats:
                        metal = np.full((S, S), float(floats['metallic_constant']) * 255.0, np.float32)
                    height = None
                    if 'height_texture' in assets:
                        hp_p = (usda.parent / assets['height_texture']).resolve()
                        if hp_p.is_file():
                            height = np.asarray(Image.open(hp_p).convert('L').resize((S, S), Image.BOX), np.float32)

                    o = np.zeros((S, S, 8), np.uint8)
                    o[..., :3] = np.clip(col + 0.5, 0, 255)
                    if nor_sx is not None:
                        o[..., 3] = np.clip(nor_sx * 42.5 + 127.5, 0, 255)
                        o[..., 4] = np.clip(nor_sy * 42.5 + 127.5, 0, 255)
                    else:
                        o[..., 3:5] = 127
                    o[..., 5] = np.clip(rough + 0.5, 0, 255) if rough is not None else 178
                    o[..., 6] = np.clip(metal + 0.5, 0, 255) if metal is not None else 0
                    o[..., 7] = np.clip(height + 0.5, 0, 255) if height is not None else 128

                    stem_clean = re.sub(r'\W', '_', alb_p.stem[:32])
                    safe = f'mod_{len(records):05d}_{stem_clean}'
                    np.save(out_dir / f'{safe}.npy', o)
                    fam_id = _guess_mod_family(mod_dir.name + '_' + alb_p.stem)
                    records.append(dict(
                        name=safe,
                        mod=mod_dir.name,
                        fam=fam_id,
                        has_nor=nor_sx is not None,
                        has_rough=rough is not None,
                        has_metal=metal is not None,
                        has_height=height is not None,
                    ))
                    if len(records) >= max_pairs:
                        break
                except Exception:
                    continue
            if len(records) >= max_pairs:
                break
        if len(records) >= max_pairs:
            break

    idx_path.write_text(json.dumps(records, indent=1), encoding='utf-8')
    print(f'[dataset] Extracted {len(records)} paired local Remix PBR materials into {out_dir}', flush=True)
    return records


def synthesize_skin_patch(rng: random.Random):
    """Synthesizes clean anime/realistic skin samples (smooth, flat normal, neutral roughness ~0.70,
    non-metallic, skin_mask=1) so the model learns strong automatic face/skin protection."""
    arr = np.zeros((S, S, 8), np.uint8)
    # Warm pale-to-tan skin tones with gentle shading gradient (anime cel & realistic)
    r0 = rng.uniform(195, 250)
    g0 = r0 * rng.uniform(0.76, 0.88)
    b0 = r0 * rng.uniform(0.65, 0.80)
    yy, xx = np.mgrid[0:S, 0:S].astype(np.float32) / S
    grad = 1.0 + rng.uniform(-0.10, 0.10) * (xx - 0.5) + rng.uniform(-0.10, 0.10) * (yy - 0.5)
    # Optional soft blush circle
    if rng.random() < 0.45:
        cx, cy = rng.uniform(0.2, 0.8), rng.uniform(0.2, 0.8)
        rad = rng.uniform(0.08, 0.25)
        blush = np.exp(-((xx - cx) ** 2 + (yy - cy) ** 2) / (2 * rad * rad)) * rng.uniform(8, 28)
    else:
        blush = 0.0
    arr[..., 0] = np.clip(r0 * grad + blush, 0, 255)
    arr[..., 1] = np.clip(g0 * grad - blush * 0.3, 0, 255)
    arr[..., 2] = np.clip(b0 * grad - blush * 0.2, 0, 255)
    arr[..., 3:5] = 127     # flat normal
    arr[..., 5] = 178       # 0.70 neutral roughness
    arr[..., 6] = 0         # non-metallic
    arr[..., 7] = 128       # neutral height
    return arr


def make_atlas_batch(samples, fams, flags, device, rng):
    """Builds a GPU batch [B, 448, 448] mixing single materials (50%) and 2-3 material UV atlases (50%)
    with realistic Source Engine lighting bake, tone jitter, blur, and DXT compression degradation."""
    B = len(samples)
    x = torch.from_numpy(np.stack(samples)).to(device).float().permute(0, 3, 1, 2)  # [B, 8, S, S]
    rgb = x[:, :3] / 255.0
    sx = (x[:, 3:4] - 127.5) / 42.5
    sy = (x[:, 4:5] - 127.5) / 42.5
    rough = x[:, 5:6] / 255.0
    metal = x[:, 6:7] / 255.0
    height = x[:, 7:8] / 255.0

    # Random flip & 90-deg rotations (rotating normal slopes accordingly!)
    for i in range(B):
        if rng.random() < 0.5:
            rgb[i] = rgb[i].flip(-1); sx[i] = -sx[i].flip(-1); sy[i] = sy[i].flip(-1)
            rough[i] = rough[i].flip(-1); metal[i] = metal[i].flip(-1); height[i] = height[i].flip(-1)
        if rng.random() < 0.5:
            rgb[i] = rgb[i].flip(-2); sx[i] = sx[i].flip(-2); sy[i] = -sy[i].flip(-2)
            rough[i] = rough[i].flip(-2); metal[i] = metal[i].flip(-2); height[i] = height[i].flip(-2)

    fam_map = torch.tensor(fams, device=device, dtype=torch.long).view(B, 1, 1).expand(B, S, S).clone()
    has_nor = torch.tensor([f[0] for f in flags], device=device, dtype=torch.float32).view(B, 1, 1, 1).expand(B, 1, S, S).clone()
    has_met = torch.tensor([f[1] for f in flags], device=device, dtype=torch.float32).view(B, 1, 1, 1).expand(B, 1, S, S).clone()
    has_hgt = torch.tensor([f[2] for f in flags], device=device, dtype=torch.float32).view(B, 1, 1, 1).expand(B, 1, S, S).clone()
    whole_fam = torch.tensor(fams, device=device, dtype=torch.long)

    # 55% of batch: compose realistic multi-material UV atlases (2-3 substances per sheet, like character outfits & weapons!)
    yy, xx = torch.meshgrid(torch.arange(S, device=device), torch.arange(S, device=device), indexing='ij')
    for i in range(B):
        if rng.random() < 0.55 and B >= 3:
            n_parts = rng.choice([2, 3])
            for _ in range(n_parts - 1):
                j = rng.randrange(B)
                if j == i:
                    continue
                w_p, h_p = rng.randint(48, S - 64), rng.randint(48, S - 64)
                x0, y0 = rng.randint(0, S - w_p), rng.randint(0, S - h_p)
                if rng.random() < 0.65:
                    mask = (xx >= x0) & (xx < x0 + w_p) & (yy >= y0) & (yy < y0 + h_p)
                else:
                    cx, cy = x0 + w_p * 0.5, y0 + h_p * 0.5
                    mask = (((xx - cx) / max(w_p * 0.5, 1.0)) ** 2 + ((yy - cy) / max(h_p * 0.5, 1.0)) ** 2) <= 1.0
                m1 = mask.unsqueeze(0)
                rgb[i] = torch.where(m1, rgb[j], rgb[i])
                sx[i] = torch.where(m1, sx[j], sx[i])
                sy[i] = torch.where(m1, sy[j], sy[i])
                rough[i] = torch.where(m1, rough[j], rough[i])
                metal[i] = torch.where(m1, metal[j], metal[i])
                height[i] = torch.where(m1, height[j], height[i])
                fam_map[i] = torch.where(mask, fam_map[j], fam_map[i])
                has_nor[i] = torch.where(m1, has_nor[j], has_nor[i])
                has_met[i] = torch.where(m1, has_met[j], has_met[i])
                has_hgt[i] = torch.where(m1, has_hgt[j], has_hgt[i])
            # Majority family for global label
            valid_f = fam_map[i][fam_map[i] >= 0]
            if valid_f.numel() > 0:
                whole_fam[i] = torch.bincount(valid_f, minlength=K).argmax()

    # Degrade albedo like real Source Engine textures (directional baked lighting + gamma/contrast + DXT block artifacts)
    s_pair = torch.cat([sx, sy], dim=1)
    inp_rgb = rgb.clone()
    if rng.random() < 0.85:
        ang = torch.empty(B, device=device).uniform_(0, 6.283)
        el = torch.empty(B, device=device).uniform_(0.35, 0.90)
        lx, ly = torch.cos(ang) * el, -torch.sin(ang).abs() * el
        z = 1.0 / torch.sqrt(1.0 + sx[:, 0] ** 2 + sy[:, 0] ** 2)
        sh = (sx[:, 0] * lx[:, None, None] + sy[:, 0] * ly[:, None, None] + 0.8) * z / 0.8
        k = (torch.empty(B, device=device).uniform_(0, 0.85) * (torch.rand(B, device=device) < 0.65)).view(B, 1, 1)
        inp_rgb = (inp_rgb * (1.0 + (sh.clamp(0.25, 1.75) - 1.0) * k)[:, None]).clamp(1e-4, 1.0)
        inp_rgb = inp_rgb ** torch.empty(B, 1, 1, 1, device=device).uniform_(0.78, 1.32)
        inp_rgb = (inp_rgb * torch.empty(B, 3, 1, 1, device=device).uniform_(0.90, 1.10)).clamp(0, 1)
        if rng.random() < 0.45:
            low_s = rng.choice([192, 224, 256, 320])
            inp_rgb = F.interpolate(F.interpolate(inp_rgb, size=(low_s, low_s), mode='area'), size=(S, S), mode='bilinear', align_corners=False)
        if rng.random() < 0.65:
            inp_rgb = common.dxt(inp_rgb)

    skin_mask = (fam_map == ID['skin']).float().unsqueeze(1)
    return dict(
        image=inp_rgb,
        whole_fam=whole_fam,
        fam_map=fam_map,
        rough=rough,
        metal=metal,
        sx=sx,
        sy=sy,
        height=height,
        skin=skin_mask,
        has_nor=has_nor,
        has_met=has_met,
        has_hgt=has_hgt,
    )
