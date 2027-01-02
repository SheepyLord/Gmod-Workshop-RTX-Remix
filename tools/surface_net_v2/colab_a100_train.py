"""Colab A100 end-to-end training & export pipeline for Surface PBR v2 (Model B ViT-L + Distilled Model A ViT-B).

Trains two complementary cross-GPU DirectML FP16 ONNX models for side-by-side in-game comparison:
  - Model B: DINOv2-ViT-L/14-reg (304M params, ~615 MB FP16) trained on full multi-source PBR corpus.
  - Model A: DINOv2-ViT-B/14-reg (86M params, ~205 MB FP16) trained on the full ground-truth corpus PLUS
             knowledge distillation from Model B over 37k unlabeled real GMod textures.

Each model is trained at native 448x448 PBR resolution and exported in TWO ONNX variants at zero extra cost:
  - *_224.onnx : 224x224 super-sampled PBR head (100% drop-in compatible with current rtx_surface_gpu.dll)
  - *_448.onnx : 448x448 native full-resolution PBR head (for ultra-sharp fabric stitches & weapon engraving)

Usage on Colab A100:
  python colab_a100_train.py \
      --drive-dir /content/drive/MyDrive/gmod_pbr_v2 \
      --work-dir /content/pbr_work \
      --stages all
"""
import argparse
import collections
import concurrent.futures as cf
import contextlib
import copy
import datetime
import gc
import gzip
import io
import json
import math
import os
import pathlib
import random
import re
import struct
import sys
import tarfile
import time
import zipfile

import numpy as np
import torch
import torch.distributed as dist
import torch.nn as nn
import torch.nn.functional as F
from PIL import Image
from torch.nn.parallel import DistributedDataParallel as DDP
from torch.utils.data import DataLoader, Dataset, WeightedRandomSampler

Image.MAX_IMAGE_PIXELS = None

_HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(_HERE))
if (_HERE.parent / 'surface_net').is_dir():
    sys.path.insert(0, str(_HERE.parent / 'surface_net'))

import common  # noqa: E402
import dataset as ds_v2  # noqa: E402
from model import FAM_SIDE, INPUT_SIDE, NUM_FAMILIES, PBR_SIDE, SurfaceDinov2Net  # noqa: E402

S = INPUT_SIDE  # 448
ID = common.ID
FAM = common.FAM
IGNORE_FAM = 255


def _ddp_rank() -> int:
    return dist.get_rank() if (dist.is_available() and dist.is_initialized()) else 0


def _ddp_world() -> int:
    return dist.get_world_size() if (dist.is_available() and dist.is_initialized()) else 1


def _is_main() -> bool:
    return _ddp_rank() == 0


def _barrier():
    if dist.is_available() and dist.is_initialized():
        dist.barrier()


# ---------------------------------------------------------------------------
# 1. Cloud PBR Dataset Fetchers (CC0 ambientCG+PolyHaven, MatSynth, Objaverse)
# ---------------------------------------------------------------------------

def _save_packed_sample(out_dir: pathlib.Path, sid: str, alb_u8: np.ndarray,
                        sx: np.ndarray | None, sy: np.ndarray | None,
                        rough_u8: np.ndarray | None, metal_u8: np.ndarray | None,
                        height_u8: np.ndarray | None, fam_id: int):
    p1 = np.zeros((S, S, 3), np.uint8)
    if sx is not None and sy is not None:
        p1[..., 0] = np.clip(sx * 42.5 + 127.5, 0, 255).astype(np.uint8)
        p1[..., 1] = np.clip(sy * 42.5 + 127.5, 0, 255).astype(np.uint8)
    else:
        p1[..., 0] = 127
        p1[..., 1] = 127
    p1[..., 2] = rough_u8 if rough_u8 is not None else 178

    p2 = np.zeros((S, S, 3), np.uint8)
    p2[..., 0] = metal_u8 if metal_u8 is not None else 0
    p2[..., 1] = height_u8 if height_u8 is not None else 128
    p2[..., 2] = np.uint8(fam_id if 0 <= fam_id < NUM_FAMILIES else IGNORE_FAM)

    Image.fromarray(alb_u8, 'RGB').save(out_dir / f'{sid}_a.jpg', format='JPEG', quality=93, subsampling=0)
    Image.fromarray(p1, 'RGB').save(out_dir / f'{sid}_p.png', format='PNG', compress_level=1)
    Image.fromarray(p2, 'RGB').save(out_dir / f'{sid}_q.png', format='PNG', compress_level=1)


def _fetch_cloud_cc0(out_dir: pathlib.Path, max_per_family: int = 220, workers: int = 24) -> list[dict]:
    out_dir.mkdir(parents=True, exist_ok=True)
    idx_p = out_dir / 'manifest.json'
    if idx_p.is_file():
        recs = json.loads(idx_p.read_text('utf-8'))
        if recs and (out_dir / f"{recs[0]['id']}_a.jpg").is_file():
            print(f'[cloud:cc0] Reusing {len(recs)} CC0 scans', flush=True)
            return recs
    raw_dir = out_dir / '_npy'
    raw_idx = raw_dir / 'index.json'
    if raw_idx.is_file():
        try:
            prev_raw = json.loads(raw_idx.read_text('utf-8'))
            if not prev_raw or not any((raw_dir / f"{r['name']}.npy").is_file() for r in prev_raw[:16]):
                raw_idx.unlink(missing_ok=True)
        except Exception:
            raw_idx.unlink(missing_ok=True)
    raw_recs = ds_v2.fetch_cc0_scans(raw_dir, max_per_family=max_per_family, workers=workers)
    recs = []
    for i, r in enumerate(raw_recs):
        np_p = raw_dir / f"{r['name']}.npy"
        if not np_p.is_file():
            continue
        arr = np.load(np_p)
        sid = f'cc0_{i:05d}'
        sx = (arr[..., 3].astype(np.float32) - 127.5) / 42.5
        sy = (arr[..., 4].astype(np.float32) - 127.5) / 42.5
        _save_packed_sample(out_dir, sid, arr[..., :3], sx if r['has_nor'] else None,
                            sy if r['has_nor'] else None, arr[..., 5], arr[..., 6], arr[..., 7], r['fam'])
        np_p.unlink(missing_ok=True)
        recs.append(dict(
            id=sid, root=str(out_dir), domain='cc0', group=r['name'],
            fam=int(r['fam']), held=(sum(map(ord, r['name'])) % 10 == 0),
            has_nor=bool(r['has_nor']), has_rough=True,
            has_metal=bool(r['has_metal'] or r['fam'] not in (ID['metal'], ID['painted'], -1)),
            has_height=bool(r['has_height']), has_dense_fam=False, has_skin_gt=True,
        ))
    idx_p.write_text(json.dumps(recs, indent=1), encoding='utf-8')
    print(f'[cloud:cc0] Ready: {len(recs)} CC0 scans', flush=True)
    return recs


def _fetch_cloud_matsynth(out_dir: pathlib.Path, max_items: int = 3500, workers: int = 16) -> list[dict]:
    out_dir.mkdir(parents=True, exist_ok=True)
    idx_p = out_dir / 'manifest.json'
    if idx_p.is_file():
        recs = json.loads(idx_p.read_text('utf-8'))
        if len(recs) >= 300:
            print(f'[cloud:matsynth] Reusing {len(recs)} MatSynth scans', flush=True)
            return recs
    try:
        import fsspec
        import pyarrow.parquet as pq
        import requests
    except ImportError:
        print('[cloud:matsynth] Skipping MatSynth (pyarrow/fsspec/requests not installed)', flush=True)
        return []

    base_url = 'https://huggingface.co/datasets/gvecchio/MatSynth/resolve/main/data/'
    try:
        listing = requests.get('https://huggingface.co/api/datasets/gvecchio/MatSynth/tree/main/data?limit=1000', timeout=60).json()
        shards = [x['path'].split('/')[-1] for x in listing if isinstance(x, dict) and x.get('path', '').endswith('.parquet')]
        shards = [s for s in shards if s.startswith(('train', 'test'))]
    except Exception as e:
        print(f'[cloud:matsynth] Catalog fetch failed ({e}); skipping', flush=True)
        return []

    MS_MAP = {
        'metal': 'metal', 'wood': 'wood', 'stone': 'stone', 'fabric': 'fabric', 'leather': 'leather',
        'plastic': 'plastic', 'ceramic': 'tile', 'concrete': 'concrete', 'ground': 'ground',
        'marble': 'marble', 'plaster': 'plaster', 'terracotta': 'brick', 'misc': None,
    }

    def _dec(col_val, mode):
        im = Image.open(io.BytesIO(col_val['bytes']))
        if im.mode in ('I;16', 'I'):
            im = Image.fromarray((np.asarray(im, np.float32) / 257.0).clip(0, 255).astype(np.uint8))
        im = im.convert(mode)
        if min(im.size) >= 1024:
            im = im.reduce(max(1, min(im.size) // 1024))
        return np.asarray(im.resize((S, S), Image.BOX), np.float32)

    def fetch_shard(shard_idx_and_name):
        sh_idx, sh_name = shard_idx_and_name
        out = []
        try:
            fh = fsspec.open(base_url + sh_name, 'rb', block_size=2**24).open()
            pf = pq.ParquetFile(fh)
            cols_avail = set(pf.schema_arrow.names)
            has_h_col = 'height' in cols_avail
            want_cols = ['basecolor', 'metallic', 'normal', 'roughness'] + (['height'] if has_h_col else [])
            for g in range(pf.num_row_groups):
                meta = pf.read_row_group(g, columns=['name', 'category', 'metadata']).to_pylist()
                keep = [i for i, r in enumerate(meta)
                        if not re.search(r'ambient ?cg|poly ?haven', str((r.get('metadata') or {}).get('source') or '').lower())]
                if not keep:
                    continue
                imgs = pf.read_row_group(g, columns=want_cols)
                for i in keep:
                    try:
                        r = meta[i]
                        q = imgs.slice(i, 1).to_pylist()[0]
                        alb = np.clip(_dec(q['basecolor'], 'RGB') + 0.5, 0, 255).astype(np.uint8)
                        n_arr = _dec(q['normal'], 'RGB') / 127.5 - 1.0
                        z = np.maximum(n_arr[..., 2], 0.14)
                        # MatSynth normals are OpenGL (+Y up) -> convert to DirectX (-Y)
                        sx = np.clip(n_arr[..., 0] / z, -2.5, 2.5)
                        sy = np.clip(-n_arr[..., 1] / z, -2.5, 2.5)
                        rgh = np.clip(_dec(q['roughness'], 'L') + 0.5, 0, 255).astype(np.uint8)
                        met = np.clip(_dec(q['metallic'], 'L') + 0.5, 0, 255).astype(np.uint8)
                        hgt = None
                        has_h = False
                        if has_h_col and q.get('height') and q['height'].get('bytes'):
                            h_f = _dec(q['height'], 'L')
                            lo, hi = float(np.percentile(h_f, 2)), float(np.percentile(h_f, 98))
                            if hi - lo > 3.0:
                                hgt = np.clip((h_f - lo) / (hi - lo) * 255.0, 0, 255).astype(np.uint8)
                                has_h = True
                        cat0 = str(r.get('category') or '').lower()
                        fn = MS_MAP.get(cat0) or common.fam_scan(str(r.get('name') or ''), cat0)
                        fam_id = ID[fn] if fn in ID else -1
                        sid = f'ms_{sh_idx:03d}_{g:02d}_{i:03d}'
                        _save_packed_sample(out_dir, sid, alb, sx, sy, rgh, met, hgt, fam_id)
                        nm = str(r.get('name') or sid)
                        out.append(dict(
                            id=sid, root=str(out_dir), domain='matsynth', group=nm,
                            fam=fam_id, held=(sum(map(ord, nm)) % 10 == 0),
                            has_nor=True, has_rough=True, has_metal=True, has_height=has_h,
                            has_dense_fam=False, has_skin_gt=True,
                        ))
                    except Exception:
                        continue
        except Exception:
            pass
        return out

    random.Random(7).shuffle(shards)
    print(f'[cloud:matsynth] Streaming from {len(shards)} parquet shards (cap={max_items})...', flush=True)
    recs = []
    t0 = time.time()
    with cf.ThreadPoolExecutor(workers) as ex:
        futs = [ex.submit(fetch_shard, (idx, sh)) for idx, sh in enumerate(shards)]
        for k, fut in enumerate(cf.as_completed(futs), 1):
            recs.extend(fut.result())
            if k % 15 == 0 or len(recs) >= max_items:
                print(f'  [matsynth] shards={k}/{len(shards)} kept={len(recs)} ({time.time() - t0:.0f}s)', flush=True)
            if len(recs) >= max_items:
                for rem in futs:
                    rem.cancel()
                break
    recs = recs[:max_items]
    idx_p.write_text(json.dumps(recs, indent=1), encoding='utf-8')
    print(f'[cloud:matsynth] Ready: {len(recs)} scans', flush=True)
    return recs


def _fetch_cloud_objaverse(out_dir: pathlib.Path, max_items: int = 8000, workers: int = 48) -> list[dict]:
    out_dir.mkdir(parents=True, exist_ok=True)
    idx_p = out_dir / 'manifest.json'
    if idx_p.is_file():
        recs = json.loads(idx_p.read_text('utf-8'))
        if len(recs) >= 500:
            print(f'[cloud:objaverse] Reusing {len(recs)} Objaverse atlases', flush=True)
            return recs
    try:
        import requests
    except ImportError:
        return []

    base_url = 'https://huggingface.co/datasets/allenai/objaverse/resolve/main/'
    ses = requests.Session()
    ses.mount('https://', requests.adapters.HTTPAdapter(pool_maxsize=128))
    # Prioritize weapons, props, vehicles, electronics, fashion — exactly what Source/GMod players spawn!
    scale = max_items / 8000.0
    WANT = {
        'weapons-military': int(3400 * scale),
        'cars-vehicles': int(1000 * scale),
        'electronics-gadgets': int(1000 * scale),
        'furniture-home': int(1000 * scale),
        'architecture': int(800 * scale),
        'fashion-style': int(800 * scale),
    }

    def get(u, js=False):
        for t in range(4):
            try:
                r = ses.get(u, timeout=60)
                if r.status_code == 200:
                    return json.loads(gzip.decompress(r.content)) if js else r.content
                if r.status_code in (403, 404):
                    return None
                if r.status_code == 429:
                    time.sleep(8 + 8 * random.random())
            except Exception:
                pass
            time.sleep(1.0 * (t + 1))
        return None

    print('[cloud:objaverse] Indexing Objaverse 1.0 CC0/CC-BY weapons & props...', flush=True)
    paths = get(base_url + 'object-paths.json.gz', True)
    if not paths:
        print('[cloud:objaverse] Could not reach HuggingFace Objaverse; skipping', flush=True)
        return []

    buckets = collections.defaultdict(list)
    with cf.ThreadPoolExecutor(24) as ex:
        for meta in ex.map(lambda i: get(base_url + f'metadata/000-{i:03d}.json.gz', True) or {}, range(160)):
            for uid, m in meta.items():
                glb = (m.get('archives') or {}).get('glb') or {}
                lic = m.get('license') or ''
                if lic not in ('by', 'cc0') or m.get('isAgeRestricted') or uid not in paths:
                    continue
                if (glb.get('textureCount') or 0) < 2 or not (150_000 <= (glb.get('size') or 0) <= 35_000_000):
                    continue
                cats = [re.sub(r'-+', '-', re.sub(r'[^a-z]+', '-', (c.get('name') if isinstance(c, dict) else str(c)).lower()).strip('-').replace('-and-', '-'))
                        for c in (m.get('categories') or [])]
                hit = [c for c in cats if c in WANT]
                if hit:
                    buckets[hit[0]].append((m.get('likeCount') or 0, m.get('viewCount') or 0, uid, paths[uid]))

    jobs = []
    for k, items in buckets.items():
        items.sort(reverse=True)
        # Pull 1.5x target candidates because some glTF materials are constant/unsuitable
        for _, _, uid, path in items[:int(WANT[k] * 1.5)]:
            jobs.append((k, uid, path))
    random.Random(13).shuffle(jobs)
    print(f'[cloud:objaverse] Fetching from {len(jobs)} candidate glTF models (target={max_items})...', flush=True)

    def _dec_tex(J, buf, idx):
        t = J['textures'][idx]
        s = t.get('source', ((t.get('extensions') or {}).get('EXT_texture_webp') or {}).get('source'))
        bv = J['bufferViews'][J['images'][s]['bufferView']]
        o = bv.get('byteOffset', 0)
        im = Image.open(io.BytesIO(buf[o:o + bv['byteLength']]))
        if min(im.size) < 256:
            raise ValueError('too small')
        im = im.convert('RGB')
        if min(im.size) >= 1024:
            im = im.reduce(max(1, min(im.size) // 1024))
        return np.asarray(im.resize((S, S), Image.BOX), np.float32)

    def one(job):
        cat, uid, path = job
        out = []
        try:
            g = get(base_url + path, False)
            if not g or g[:4] != b'glTF':
                return out
            n = struct.unpack('<I', g[12:16])[0]
            J = json.loads(g[20:20 + n])
            buf = g[20 + n + 8:]
            seen = set()
            for j, mat in enumerate(J.get('materials') or []):
                p = mat.get('pbrMetallicRoughness') or {}
                c_i = p.get('baseColorTexture')
                r_i = p.get('metallicRoughnessTexture')
                if not c_i or not r_i or mat.get('alphaMode') == 'BLEND':
                    continue
                if (c_i['index'], r_i['index']) in seen or 'KHR_materials_pbrSpecularGlossiness' in (mat.get('extensions') or {}):
                    continue
                seen.add((c_i['index'], r_i['index']))
                try:
                    cfac = np.asarray((p.get('baseColorFactor') or [1, 1, 1, 1])[:3], np.float32) ** (1.0 / 2.2)
                    alb = np.clip(_dec_tex(J, buf, c_i['index']) * cfac + 0.5, 0, 255).astype(np.uint8)
                    mr = _dec_tex(J, buf, r_i['index'])
                    rgh = np.clip(mr[..., 1] * p.get('roughnessFactor', 1.0) + 0.5, 0, 255).astype(np.uint8)
                    met = np.clip(mr[..., 2] * p.get('metallicFactor', 1.0) + 0.5, 0, 255).astype(np.uint8)
                    if float(alb.std()) < 6.0 or (float(rgh.std()) < 3.0 and float(met.std()) < 3.0):
                        continue
                    sx = sy = None
                    has_nor = False
                    if mat.get('normalTexture'):
                        qn = _dec_tex(J, buf, mat['normalTexture']['index']) / 127.5 - 1.0
                        z = np.maximum(qn[..., 2], 0.14)
                        # glTF normals are OpenGL (+Y up) -> DirectX (-Y)
                        sx = np.clip(qn[..., 0] / z, -2.5, 2.5)
                        sy = np.clip(-qn[..., 1] / z, -2.5, 2.5)
                        has_nor = True
                    sid = f'ob_{uid[:12]}_{j}'
                    _save_packed_sample(out_dir, sid, alb, sx, sy, rgh, met, None, -1)
                    out.append(dict(
                        id=sid, root=str(out_dir),
                        domain='ob_weapon' if cat == 'weapons-military' else 'ob_prop',
                        group=uid, fam=-1, held=(sum(map(ord, uid)) % 10 == 0),
                        has_nor=has_nor, has_rough=True, has_metal=True, has_height=False,
                        has_dense_fam=False, has_skin_gt=True,
                    ))
                    if len(out) >= 2:
                        break
                except Exception:
                    continue
        except Exception:
            pass
        return out

    recs = []
    t0 = time.time()
    with cf.ThreadPoolExecutor(workers) as ex:
        futs = [ex.submit(one, jb) for jb in jobs]
        for k, fut in enumerate(cf.as_completed(futs), 1):
            recs.extend(fut.result())
            if k % 500 == 0 or len(recs) >= max_items:
                print(f'  [objaverse] checked={k}/{len(jobs)} kept={len(recs)} ({time.time() - t0:.0f}s)', flush=True)
            if len(recs) >= max_items:
                for rem in futs:
                    rem.cancel()
                break
    recs = recs[:max_items]
    idx_p.write_text(json.dumps(recs, indent=1), encoding='utf-8')
    print(f'[cloud:objaverse] Ready: {len(recs)} atlases', flush=True)
    return recs


# ---------------------------------------------------------------------------
# 2. Local Upload Bundle Unpacking (.tar shards + wspbr.zip + unlabeled zips)
# ---------------------------------------------------------------------------

def _unpack_tar_shard(tar_path: pathlib.Path, dst_dir: pathlib.Path) -> list[dict]:
    if not tar_path.is_file():
        return []
    dst_dir.mkdir(parents=True, exist_ok=True)
    manifest_p = dst_dir / 'manifest.json'
    if not manifest_p.is_file():
        print(f'[unpack] Extracting {tar_path.name} -> {dst_dir}...', flush=True)
        with tarfile.open(tar_path, 'r') as tf:
            tf.extractall(dst_dir)
    if not manifest_p.is_file():
        return []
    recs = json.loads(manifest_p.read_text('utf-8'))
    for r in recs:
        r['root'] = str(dst_dir)
    return recs


def _unpack_wspbr_zip(zip_path: pathlib.Path, dst_dir: pathlib.Path) -> list[dict]:
    if not zip_path.is_file():
        return []
    dst_dir.mkdir(parents=True, exist_ok=True)
    manifest_p = dst_dir / 'manifest.json'
    if manifest_p.is_file():
        recs = json.loads(manifest_p.read_text('utf-8'))
        if len(recs) >= 50:
            for r in recs:
                r['root'] = str(dst_dir)
            print(f'[unpack:wspbr] Reusing {len(recs)} GMod Workshop PBR sheets', flush=True)
            return recs

    print(f'[unpack:wspbr] Converting {zip_path.name} -> {dst_dir}...', flush=True)
    with zipfile.ZipFile(zip_path) as zf:
        index = json.loads(zf.read('index.json'))

    def one(item):
        k, info = item
        try:
            with zipfile.ZipFile(zip_path) as z2:
                c = np.asarray(Image.open(io.BytesIO(z2.read(f'{k}_c.jpg'))).convert('RGB').resize((S, S), Image.BOX), np.uint8)
                n_im = np.asarray(Image.open(io.BytesIO(z2.read(f'{k}_n.jpg'))).convert('RGB').resize((S, S), Image.BOX), np.float32)
                m = np.asarray(Image.open(io.BytesIO(z2.read(f'{k}_m.jpg'))).convert('L').resize((S, S), Image.BOX), np.uint8)
            # In wspbr.zip: n_im[..., 0:2] = DirectX normal XY, n_im[..., 2] = roughness!
            nx = n_im[..., 0] / 127.5 - 1.0
            ny = n_im[..., 1] / 127.5 - 1.0
            nz = np.sqrt(np.clip(1.0 - nx * nx - ny * ny, 0.02, 1.0))
            sx = np.clip(nx / nz, -2.5, 2.5)
            sy = np.clip(ny / nz, -2.5, 2.5)
            rgh = np.clip(n_im[..., 2] + 0.5, 0, 255).astype(np.uint8)
            has_met = bool(float(m.std()) > 14.0 or float(m.mean()) < 24.0)
            sid = f'ws_{int(k):05d}'
            _save_packed_sample(dst_dir, sid, c, sx if info.get('nor', True) else None,
                                sy if info.get('nor', True) else None, rgh, m if has_met else None, None, -1)
            kind = info.get('kind', 'prop')
            return dict(
                id=sid, root=str(dst_dir),
                domain='wspbr_weapon' if kind == 'weapon' else ('wspbr_char' if kind == 'character' else 'wspbr_prop'),
                group=f'wspbr_{k}', fam=-1, held=bool(info.get('held', int(k) % 12 == 0)),
                has_nor=bool(info.get('nor', True)), has_rough=True, has_metal=has_met, has_height=False,
                has_dense_fam=False, has_skin_gt=(kind != 'character'),
            )
        except Exception:
            return None

    recs = []
    with cf.ThreadPoolExecutor(16) as ex:
        for r in ex.map(one, index.items()):
            if r is not None:
                recs.append(r)
    manifest_p.write_text(json.dumps(recs, indent=1), encoding='utf-8')
    print(f'[unpack:wspbr] Ready: {len(recs)} sheets', flush=True)
    return recs


# ---------------------------------------------------------------------------
# 3. PyTorch Dataset + Domain-Balanced Sampling + On-GPU Atlas & Source Degradation
# ---------------------------------------------------------------------------

class PackedPbrDataset(Dataset):
    """Loads 448x448 packed PBR samples ([alb, sx, sy, rough, metal, height, fam_u8]) with fast disk I/O."""

    def __init__(self, records: list[dict]):
        self.records = records

    def __len__(self):
        return len(self.records)

    def __getitem__(self, idx):
        r = self.records[idx]
        root = r['root']
        sid = r['id']
        alb = np.asarray(Image.open(os.path.join(root, f'{sid}_a.jpg')).convert('RGB'), np.uint8)
        p1 = np.asarray(Image.open(os.path.join(root, f'{sid}_p.png')).convert('RGB'), np.uint8)
        p2 = np.asarray(Image.open(os.path.join(root, f'{sid}_q.png')).convert('RGB'), np.uint8)
        # Pack into [9, S, S] uint8: R,G,B, sx_u8, sy_u8, rough, metal, height, fam_u8
        out = np.empty((9, S, S), np.uint8)
        out[0:3] = alb.transpose(2, 0, 1)
        out[3:6] = p1.transpose(2, 0, 1)
        out[6:9] = p2.transpose(2, 0, 1)
        is_game = 1.0 if r['domain'] in ('rpai_char', 'gma_char', 'gma_map', 'wspbr_weapon', 'wspbr_prop', 'wspbr_char') else 0.0
        is_tiling = 1.0 if r['domain'] in ('cc0', 'matsynth', 'gma_map') else 0.0
        flags = np.array([
            1.0 if r.get('has_nor') else 0.0,
            1.0 if r.get('has_rough', True) else 0.0,
            1.0 if r.get('has_metal') else 0.0,
            1.0 if r.get('has_height') else 0.0,
            1.0 if r.get('has_skin_gt') else 0.0,
            is_game,
            is_tiling,
        ], dtype=np.float32)
        whole_fam = int(r.get('fam', -1))
        return torch.from_numpy(out), torch.tensor(whole_fam, dtype=torch.long), torch.from_numpy(flags)


def _build_domain_weights(records: list[dict]) -> torch.DoubleTensor:
    """Balances domain sampling so characters, weapons, maps, and physical scans each get optimal share."""
    TARGET_SHARE = {
        'rpai_char': 0.21,
        'gma_char': 0.09,
        'wspbr_char': 0.02,
        'wspbr_weapon': 0.08,
        'wspbr_prop': 0.04,
        'ob_weapon': 0.12,
        'ob_prop': 0.06,
        'gma_map': 0.20,
        'cc0': 0.09,
        'matsynth': 0.09,
    }
    counts = collections.Counter(r['domain'] for r in records)
    weights = []
    for r in records:
        d = r['domain']
        share = TARGET_SHARE.get(d, 0.05)
        w = share / max(counts[d], 1)
        # Slightly boost high-contrast metallic & height-mapped samples so strong PBR pops cleanly!
        if r.get('metal_frac', 0.0) > 0.08:
            w *= 1.25
        if r.get('has_height'):
            w *= 1.15
        weights.append(w)
    return torch.DoubleTensor(weights)


def gpu_augment_batch(pack_u8: torch.Tensor, whole_fam: torch.Tensor, flags: torch.Tensor,
                      device: torch.device, rng: random.Random, is_train: bool = True) -> dict:
    """Applies geometry transforms, multi-material UV atlas mixing, and realistic Source Engine degradation on GPU."""
    x = pack_u8.to(device, non_blocking=True)
    whole_fam = whole_fam.to(device, non_blocking=True)
    flags = flags.to(device, non_blocking=True)
    B = x.shape[0]

    rgb = x[:, 0:3].float() / 255.0
    sx = (x[:, 3:4].float() - 127.5) / 42.5
    sy = (x[:, 4:5].float() - 127.5) / 42.5
    rough = (x[:, 5:6].float() / 255.0).clamp(0.038, 1.0)
    metal = x[:, 6:7].float() / 255.0
    height = x[:, 7:8].float() / 255.0
    fam_raw = x[:, 8].long()
    fam_map = torch.where(fam_raw < NUM_FAMILIES, fam_raw, torch.full_like(fam_raw, -1))

    has_nor = flags[:, 0].view(B, 1, 1, 1).expand(B, 1, S, S).clone()
    has_rgh = flags[:, 1].view(B, 1, 1, 1).expand(B, 1, S, S).clone()
    has_met = flags[:, 2].view(B, 1, 1, 1).expand(B, 1, S, S).clone()
    has_hgt = flags[:, 3].view(B, 1, 1, 1).expand(B, 1, S, S).clone()
    has_skn = flags[:, 4].view(B, 1, 1, 1).expand(B, 1, S, S).clone()
    is_game = flags[:, 5]
    is_tiling = flags[:, 6]

    if is_train:
        # 1. Exact geometric flips & 90-degree rotations (rotating DirectX tangent slopes sx, sy consistently!)
        for i in range(B):
            if rng.random() < 0.5:
                rgb[i] = rgb[i].flip(-1)
                sx[i] = -sx[i].flip(-1)
                sy[i] = sy[i].flip(-1)
                rough[i] = rough[i].flip(-1)
                metal[i] = metal[i].flip(-1)
                height[i] = height[i].flip(-1)
                fam_map[i] = fam_map[i].flip(-1)
            if rng.random() < 0.5:
                rgb[i] = rgb[i].flip(-2)
                sx[i] = sx[i].flip(-2)
                sy[i] = -sy[i].flip(-2)
                rough[i] = rough[i].flip(-2)
                metal[i] = metal[i].flip(-2)
                height[i] = height[i].flip(-2)
                fam_map[i] = fam_map[i].flip(-2)
            # Random crop & zoom on tiling scans/maps for UV scale invariance
            if is_tiling[i].item() > 0.5 and rng.random() < 0.35:
                crop = rng.randint(int(S * 0.65), S - 16)
                y0 = rng.randint(0, S - crop)
                x0 = rng.randint(0, S - crop)
                sl = slice(y0, y0 + crop), slice(x0, x0 + crop)
                rgb[i:i+1] = F.interpolate(rgb[i:i+1, :, sl[0], sl[1]], size=(S, S), mode='bilinear', align_corners=False)
                sx[i:i+1] = F.interpolate(sx[i:i+1, :, sl[0], sl[1]], size=(S, S), mode='bilinear', align_corners=False)
                sy[i:i+1] = F.interpolate(sy[i:i+1, :, sl[0], sl[1]], size=(S, S), mode='bilinear', align_corners=False)
                rough[i:i+1] = F.interpolate(rough[i:i+1, :, sl[0], sl[1]], size=(S, S), mode='bilinear', align_corners=False)
                metal[i:i+1] = F.interpolate(metal[i:i+1, :, sl[0], sl[1]], size=(S, S), mode='bilinear', align_corners=False)
                height[i:i+1] = F.interpolate(height[i:i+1, :, sl[0], sl[1]], size=(S, S), mode='bilinear', align_corners=False)
                fam_map[i:i+1] = F.interpolate(fam_map[i:i+1].unsqueeze(1).float()[:, :, sl[0], sl[1]], size=(S, S), mode='nearest').squeeze(1).long()

        # 2. Multi-material UV atlas composition (45% of batch): teaches sharp boundaries between cloth/metal/leather/skin!
        yy, xx = torch.meshgrid(torch.arange(S, device=device), torch.arange(S, device=device), indexing='ij')
        for i in range(B):
            if rng.random() < 0.45 and B >= 3:
                n_parts = rng.choice([2, 2, 3])
                for _ in range(n_parts - 1):
                    j = rng.randrange(B)
                    if j == i:
                        continue
                    w_p, h_p = rng.randint(44, S - 64), rng.randint(44, S - 64)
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
                    has_rgh[i] = torch.where(m1, has_rgh[j], has_rgh[i])
                    has_met[i] = torch.where(m1, has_met[j], has_met[i])
                    has_hgt[i] = torch.where(m1, has_hgt[j], has_hgt[i])
                    has_skn[i] = torch.where(m1, has_skn[j], has_skn[i])
                valid_f = fam_map[i][fam_map[i] >= 0]
                if valid_f.numel() > 0:
                    whole_fam[i] = torch.bincount(valid_f, minlength=NUM_FAMILIES).argmax()

        # 3. Realistic Source Engine degradation (gentle top-lit bias so shading-to-normal cues stay consistent!)
        inp_rgb = rgb.clone()
        if rng.random() < 0.80:
            strength = torch.where(is_game > 0.5, torch.full((B,), 0.30, device=device), torch.ones(B, device=device))
            # Mild overhead-biased directional variation (never random 360-deg bottom/side flip that scrambles normal signs)
            lx = torch.empty(B, device=device).uniform_(-0.25, 0.25)
            ly = torch.empty(B, device=device).uniform_(-0.75, -0.35)
            z = 1.0 / torch.sqrt(1.0 + sx[:, 0] ** 2 + sy[:, 0] ** 2)
            sh = (sx[:, 0] * lx[:, None, None] + sy[:, 0] * ly[:, None, None] + 0.88) * z / 0.88
            k = (torch.empty(B, device=device).uniform_(0, 0.28) * (torch.rand(B, device=device) < 0.45) * strength).view(B, 1, 1)
            inp_rgb = (inp_rgb * (1.0 + (sh.clamp(0.55, 1.45) - 1.0) * k)[:, None]).clamp(1e-4, 1.0)
            gam = 1.0 + (torch.empty(B, device=device).uniform_(-0.18, 0.22) * strength).view(B, 1, 1, 1)
            inp_rgb = inp_rgb ** gam
            tint = 1.0 + (torch.empty(B, 3, device=device).uniform_(-0.07, 0.07) * strength[:, None]).view(B, 3, 1, 1)
            inp_rgb = (inp_rgb * tint).clamp(0.0, 1.0)
            if rng.random() < 0.35:
                low_s = rng.choice([192, 224, 256, 320])
                inp_rgb = F.interpolate(F.interpolate(inp_rgb, size=(low_s, low_s), mode='area'), size=(S, S), mode='bilinear', align_corners=False)
            if rng.random() < 0.50:
                inp_rgb = common.dxt(inp_rgb)
    else:
        inp_rgb = rgb

    skin_mask = (fam_map == ID['skin']).float().unsqueeze(1)
    return dict(
        image=inp_rgb,
        whole_fam=whole_fam,
        fam_map=fam_map,
        rough=rough,
        metal=metal,
        sx=sx.clamp(-2.4, 2.4),
        sy=sy.clamp(-2.4, 2.4),
        height=height,
        skin=skin_mask,
        has_nor=has_nor,
        has_rgh=has_rgh,
        has_met=has_met,
        has_hgt=has_hgt,
        has_skn=has_skn,
    )


# ---------------------------------------------------------------------------
# 4. Strong-PBR Multi-Scale Loss Suite (Vivid Normals, Crisp Metal, Safe Skin)
# ---------------------------------------------------------------------------

def _grad_l1(pred: torch.Tensor, gt: torch.Tensor, mask: torch.Tensor) -> torch.Tensor:
    loss = pred.new_tensor(0.0)
    for step in (1, 2):
        dx_p = pred[:, :, :, step:] - pred[:, :, :, :-step]
        dx_g = gt[:, :, :, step:] - gt[:, :, :, :-step]
        mx = mask[:, :, :, step:] * mask[:, :, :, :-step]
        dy_p = pred[:, :, step:, :] - pred[:, :, :-step, :]
        dy_g = gt[:, :, step:, :] - gt[:, :, :-step, :]
        my = mask[:, :, step:, :] * mask[:, :, :-step, :]
        loss = loss + ((dx_p - dx_g).abs() * mx).sum() / mx.sum().clamp_min(1.0)
        loss = loss + ((dy_p - dy_g).abs() * my).sum() / my.sum().clamp_min(1.0)
    return loss * 0.25


def compute_strong_pbr_loss(whole_logits: torch.Tensor, fam_logits: torch.Tensor,
                            pbr_pred: torch.Tensor, batch: dict) -> tuple[torch.Tensor, dict]:
    pbr_side = pbr_pred.shape[-1]
    fam_gt = F.interpolate(batch['fam_map'].unsqueeze(1).float(), size=(FAM_SIDE, FAM_SIDE), mode='nearest').squeeze(1).long()

    def _res(t, mode='area'):
        return t if t.shape[-1] == pbr_side else F.interpolate(t, size=(pbr_side, pbr_side), mode=mode)

    rough_gt = _res(batch['rough'])
    metal_gt = _res(batch['metal'])
    sx_gt = _res(batch['sx']).clamp(-2.4, 2.4)
    sy_gt = _res(batch['sy']).clamp(-2.4, 2.4)
    height_gt = _res(batch['height'])
    skin_gt = _res(batch['skin'])

    has_nor = _res(batch['has_nor'], 'nearest')
    has_rgh = _res(batch['has_rgh'], 'nearest')
    has_met = _res(batch['has_met'], 'nearest')
    has_hgt = _res(batch['has_hgt'], 'nearest')
    has_skn = _res(batch['has_skn'], 'nearest')

    # 1. Global + Dense 18-family classification
    valid_w = batch['whole_fam'] >= 0
    loss_whole = F.cross_entropy(whole_logits[valid_w], batch['whole_fam'][valid_w], label_smoothing=0.03) if valid_w.any() else whole_logits.sum() * 0.0
    loss_fam = F.cross_entropy(fam_logits, fam_gt, ignore_index=-1) if (fam_gt >= 0).any() else fam_logits.sum() * 0.0

    # 2. Vivid Roughness: upweight glossy/satin regions (< 0.48) + multi-scale gradient sharpness!
    pred_r = pbr_pred[:, 0:1]
    r_w = has_rgh * (1.0 + 0.9 * (rough_gt < 0.48).float())
    loss_r_l1 = ((pred_r - rough_gt).abs() * r_w).sum() / r_w.sum().clamp_min(1.0)
    loss_r_g = _grad_l1(pred_r, rough_gt, has_rgh)
    loss_rough = loss_r_l1 + 0.65 * loss_r_g

    # 3. Crisp Metallic: 3.2x positive metal weight + BCE + edge sharpness so metal pops vs plastic!
    pred_m = pbr_pred[:, 1:2].clamp(1e-4, 1.0 - 1e-4)
    m_w = has_met * (1.0 + 2.2 * (metal_gt > 0.45).float())
    loss_m_l1 = ((pred_m - metal_gt).abs() * m_w).sum() / m_w.sum().clamp_min(1.0)
    loss_m_bce = (F.binary_cross_entropy(pred_m, metal_gt.clamp(0.0, 1.0), reduction='none') * m_w).sum() / m_w.sum().clamp_min(1.0)
    loss_m_g = _grad_l1(pred_m, metal_gt, has_met)
    loss_metal = loss_m_l1 + 0.35 * loss_m_bce + 0.50 * loss_m_g

    # 4. Crisp DirectX Tangent Normals: High-Slope-Weighted L1 + 3D Cosine + Explicit Magnitude + Per-Image RMS Energy!
    #    Magnitude + RMS energy terms prevent zero-mean L1 Bayesian shrinkage (which otherwise collapses slopes to ~5% of GT).
    pred_sx, pred_sy = pbr_pred[:, 2:3], pbr_pred[:, 3:4]
    gt_mag = torch.sqrt(sx_gt * sx_gt + sy_gt * sy_gt + 1e-4)
    pr_mag = torch.sqrt(pred_sx * pred_sx + pred_sy * pred_sy + 1e-4)
    n_w = has_nor * (1.0 + 3.5 * gt_mag.clamp(0.0, 1.5))
    n_w_denom = n_w.sum().clamp_min(1.0)
    loss_n_l1 = (((pred_sx - sx_gt).abs() + (pred_sy - sy_gt).abs()) * 0.5 * n_w).sum() / n_w_denom
    np_vec = F.normalize(torch.cat([pred_sx, pred_sy, torch.ones_like(pred_sx)], dim=1), dim=1)
    ng_vec = F.normalize(torch.cat([sx_gt, sy_gt, torch.ones_like(sx_gt)], dim=1), dim=1)
    loss_n_cos = ((1.0 - (np_vec * ng_vec).sum(dim=1, keepdim=True)) * n_w).sum() / n_w_denom
    loss_n_mag = ((pr_mag - gt_mag).abs() * n_w).sum() / n_w_denom
    has_img = (has_nor.sum(dim=(1, 2, 3)) > 100.0)
    if has_img.any():
        cnt = has_nor[has_img].sum(dim=(1, 2, 3)).clamp_min(1.0)
        gt_rms = torch.sqrt((((sx_gt[has_img] ** 2 + sy_gt[has_img] ** 2) * has_nor[has_img]).sum(dim=(1, 2, 3)) / cnt) + 1e-4)
        pr_rms = torch.sqrt((((pred_sx[has_img] ** 2 + pred_sy[has_img] ** 2) * has_nor[has_img]).sum(dim=(1, 2, 3)) / cnt) + 1e-4)
        loss_n_rms = torch.log((pr_rms + 0.04) / (gt_rms + 0.04)).abs().mean()
    else:
        loss_n_rms = pred_sx.sum() * 0.0
    loss_n_g = 0.5 * (_grad_l1(pred_sx, sx_gt, has_nor) + _grad_l1(pred_sy, sy_gt, has_nor))
    loss_nor = loss_n_l1 + 1.15 * loss_n_cos + 0.90 * loss_n_mag + 0.65 * loss_n_rms + 0.35 * loss_n_g

    # 5. POM Height: L1 + Multi-Scale Gradient + Dense Height-to-Normal Integrability (-grad(H) <-> GT normal)
    pred_h = pbr_pred[:, 4:5]
    h_denom = has_hgt.sum().clamp_min(1.0)
    loss_h_l1 = ((pred_h - height_gt).abs() * has_hgt).sum() / h_denom
    loss_h_g = _grad_l1(pred_h, height_gt, has_hgt)
    dhx = -(pred_h[:, :, 1:-1, 2:] - pred_h[:, :, 1:-1, :-2]) * 10.0
    dhy = -(pred_h[:, :, 2:, 1:-1] - pred_h[:, :, :-2, 1:-1]) * 10.0
    nw_c = n_w[:, :, 1:-1, 1:-1]
    h_vec = F.normalize(torch.cat([dhx, dhy, torch.ones_like(dhx)], dim=1), dim=1)
    g_vec = F.normalize(torch.cat([sx_gt[:, :, 1:-1, 1:-1], sy_gt[:, :, 1:-1, 1:-1], torch.ones_like(dhx)], dim=1), dim=1)
    loss_h_nor = ((1.0 - (h_vec * g_vec).sum(dim=1, keepdim=True)) * nw_c).sum() / nw_c.sum().clamp_min(1.0)
    loss_hgt = loss_h_l1 + 0.85 * loss_h_g + 0.45 * loss_h_nor

    # 6. Ironclad Anime Face / Skin / Eye Protection: Weighted BCE + Dice
    pred_s = pbr_pred[:, 5:6].clamp(1e-4, 1.0 - 1e-4)
    sk_w = has_skn * (1.0 + 2.0 * (skin_gt > 0.5).float())
    loss_s_bce = (F.binary_cross_entropy(pred_s, skin_gt, reduction='none') * sk_w).sum() / sk_w.sum().clamp_min(1.0)
    inter = (pred_s * skin_gt * has_skn).sum()
    dice = 1.0 - (2.0 * inter + 1.0) / (((pred_s + skin_gt) * has_skn).sum() + 1.0)
    loss_skin = loss_s_bce + 0.45 * dice

    total = (0.40 * loss_whole + 0.70 * loss_fam + 2.4 * loss_rough + 2.6 * loss_metal +
             3.2 * loss_nor + 1.2 * loss_hgt + 1.1 * loss_skin)
    stats = dict(
        tot=float(total.detach()), fam=float(loss_fam.detach()), r=float(loss_r_l1.detach()),
        m=float(loss_m_l1.detach()), n=float(loss_n_l1.detach()), nr=float(loss_n_rms.detach()),
        h=float(loss_h_l1.detach()), s=float(loss_s_bce.detach()),
    )
    return total, stats


# ---------------------------------------------------------------------------
# 5. Teacher Distillation over Unlabeled GMod Textures (corpus256 + stock256 + ws256)
# ---------------------------------------------------------------------------

class UnlabeledZipDataset(Dataset):
    def __init__(self, zip_paths: list[pathlib.Path], max_images: int = 38000):
        self.items = []
        for zp in zip_paths:
            if not zp.is_file():
                continue
            with zipfile.ZipFile(zp) as zf:
                names = [n for n in zf.namelist() if n.lower().endswith(('.jpg', '.jpeg', '.png'))]
            for n in names:
                self.items.append((str(zp), n))
        random.Random(99).shuffle(self.items)
        self.items = self.items[:max_images]
        self._zcache = {}

    def __len__(self):
        return len(self.items)

    def __getitem__(self, idx):
        zp, name = self.items[idx]
        zf = self._zcache.get(zp)
        if zf is None:
            zf = zipfile.ZipFile(zp)
            self._zcache[zp] = zf
        try:
            im = Image.open(io.BytesIO(zf.read(name))).convert('RGB').resize((S, S), Image.BILINEAR)
            arr = np.asarray(im, np.uint8).transpose(2, 0, 1)
        except Exception:
            arr = np.full((3, S, S), 128, np.uint8)
        return torch.from_numpy(arr), idx


@torch.no_grad()
def generate_teacher_distill_cache(teacher: SurfaceDinov2Net, zip_paths: list[pathlib.Path],
                                   out_dir: pathlib.Path, device: torch.device,
                                   batch_size: int = 48, max_images: int = 30000) -> pathlib.Path:
    """Runs Model B (ViT-L) over unlabeled real GMod textures to build compact soft targets for Model A."""
    rank, world = _ddp_rank(), _ddp_world()
    if _is_main():
        out_dir.mkdir(parents=True, exist_ok=True)
    _barrier()
    meta_p = out_dir / 'distill_meta.json'
    if meta_p.is_file():
        m = json.loads(meta_p.read_text('utf-8'))
        if m.get('count', 0) >= 1000:
            if _is_main():
                print(f"[distill] Reusing {m['count']} teacher soft targets in {out_dir}", flush=True)
            return out_dir

    ds = UnlabeledZipDataset(zip_paths, max_images=max_images)
    if len(ds) == 0:
        return out_dir
    if world > 1:
        ds.items = ds.items[rank::world]
    loader = DataLoader(ds, batch_size=batch_size, shuffle=False, num_workers=6, pin_memory=True)
    teacher.eval()
    dtype = torch.bfloat16 if (device.type == 'cuda' and torch.cuda.get_device_capability()[0] >= 8) else torch.float16
    if _is_main():
        print(f'[distill] Generating ViT-L teacher soft targets ({len(ds)}/rank x {world} GPUs)...', flush=True)
    t0 = time.time()
    saved = 0
    for b_idx, (imgs_u8, idxs) in enumerate(loader):
        x = imgs_u8.to(device, non_blocking=True).float() / 255.0
        with torch.amp.autocast('cuda', dtype=dtype, enabled=device.type == 'cuda'):
            w_l, f_l, pbr = teacher(x)
        w_l = w_l.float().cpu().numpy().astype(np.float16)
        f_small = F.interpolate(f_l.float(), size=(56, 56), mode='area').cpu().numpy().astype(np.float16)
        pbr_224 = F.interpolate(pbr.float(), size=(224, 224), mode='area').cpu().numpy()
        pbr_u8 = np.empty_like(pbr_224, dtype=np.uint8)
        pbr_u8[:, 0] = np.clip(pbr_224[:, 0] * 255.0 + 0.5, 0, 255)
        pbr_u8[:, 1] = np.clip(pbr_224[:, 1] * 255.0 + 0.5, 0, 255)
        pbr_u8[:, 2] = np.clip(pbr_224[:, 2] * 42.5 + 127.5, 0, 255)
        pbr_u8[:, 3] = np.clip(pbr_224[:, 3] * 42.5 + 127.5, 0, 255)
        pbr_u8[:, 4] = np.clip(pbr_224[:, 4] * 255.0 + 0.5, 0, 255)
        pbr_u8[:, 5] = np.clip(pbr_224[:, 5] * 255.0 + 0.5, 0, 255)
        cname = f'chunk_{rank}_{b_idx:04d}.npz' if world > 1 else f'chunk_{b_idx:04d}.npz'
        np.savez(
            out_dir / cname,
            imgs=imgs_u8.numpy(),
            whole=w_l,
            fam56=f_small,
            pbr224=pbr_u8,
        )
        saved += len(idxs)
        if _is_main() and ((b_idx + 1) % 25 == 0 or saved == len(ds)):
            print(f'  [distill rank0] {saved}/{len(ds)} ({time.time() - t0:.0f}s)', flush=True)
    _barrier()
    if _is_main():
        all_chunks = sorted(out_dir.glob('chunk_*.npz'))
        meta_p.write_text(json.dumps(dict(count=saved * world, chunks=len(all_chunks))), encoding='utf-8')
        print(f'[distill] Done: {len(all_chunks)} chunks (~{saved * world} images) in {time.time() - t0:.0f}s', flush=True)
    _barrier()
    return out_dir


class DistillChunkSampler:
    """Streams random mini-batches from Model B's teacher-labeled GMod texture chunks."""

    def __init__(self, distill_dir: pathlib.Path, seed: int = 123):
        self.chunks = sorted(distill_dir.glob('chunk_*.npz'))
        self.rng = random.Random(seed)
        self._cur = None
        self._pos = 0

    def available(self) -> bool:
        return len(self.chunks) > 0

    def next_batch(self, batch_size: int, device: torch.device):
        if self._cur is None or self._pos + batch_size > len(self._cur['imgs']):
            cp = self.rng.choice(self.chunks)
            d = np.load(cp)
            self._cur = {k: d[k] for k in ('imgs', 'whole', 'fam56', 'pbr224')}
            self._pos = 0
        s = slice(self._pos, self._pos + batch_size)
        self._pos += batch_size
        imgs = torch.from_numpy(self._cur['imgs'][s]).to(device, non_blocking=True).float() / 255.0
        whole = torch.from_numpy(self._cur['whole'][s]).to(device, non_blocking=True).float()
        fam56 = torch.from_numpy(self._cur['fam56'][s]).to(device, non_blocking=True).float()
        p_u8 = torch.from_numpy(self._cur['pbr224'][s]).to(device, non_blocking=True).float()
        pbr = torch.stack([
            p_u8[:, 0] / 255.0,
            p_u8[:, 1] / 255.0,
            (p_u8[:, 2] - 127.5) / 42.5,
            (p_u8[:, 3] - 127.5) / 42.5,
            p_u8[:, 4] / 255.0,
            p_u8[:, 5] / 255.0,
        ], dim=1)
        # Random horizontal flip consistently on teacher targets too
        if self.rng.random() < 0.5:
            imgs = imgs.flip(-1)
            fam56 = fam56.flip(-1)
            pbr = pbr.flip(-1)
            pbr[:, 2] = -pbr[:, 2]
        return imgs, whole, fam56, pbr


def compute_distill_loss(s_whole, s_fam, s_pbr, t_whole, t_fam56, t_pbr224):
    T = 2.0
    loss_w = F.kl_div(F.log_softmax(s_whole / T, dim=1), F.softmax(t_whole / T, dim=1), reduction='batchmean') * (T * T)
    s_fam56 = F.interpolate(s_fam, size=(56, 56), mode='area')
    loss_f = F.kl_div(
        F.log_softmax(s_fam56 / T, dim=1), F.softmax(t_fam56 / T, dim=1), reduction='none'
    ).sum(dim=1).mean() * (T * T)
    s_pbr224 = F.interpolate(s_pbr, size=(224, 224), mode='area') if s_pbr.shape[-1] != 224 else s_pbr
    loss_r = F.l1_loss(s_pbr224[:, 0:1], t_pbr224[:, 0:1])
    loss_m = F.l1_loss(s_pbr224[:, 1:2], t_pbr224[:, 1:2])
    s_mag = torch.sqrt(s_pbr224[:, 2:3] ** 2 + s_pbr224[:, 3:4] ** 2 + 1e-4)
    t_mag = torch.sqrt(t_pbr224[:, 2:3] ** 2 + t_pbr224[:, 3:4] ** 2 + 1e-4)
    loss_n = F.l1_loss(s_pbr224[:, 2:4], t_pbr224[:, 2:4]) + 0.75 * F.l1_loss(s_mag, t_mag)
    loss_h = F.l1_loss(s_pbr224[:, 4:5], t_pbr224[:, 4:5])
    loss_s = F.l1_loss(s_pbr224[:, 5:6], t_pbr224[:, 5:6])
    return 0.35 * loss_w + 0.55 * loss_f + 2.0 * loss_r + 2.2 * loss_m + 2.4 * loss_n + 0.9 * loss_h + 0.9 * loss_s


# ---------------------------------------------------------------------------
# 6. Dual-Resolution FP16 ONNX Exporter (224 drop-in + 448 native)
# ---------------------------------------------------------------------------

class Fp16ExportWrapper(nn.Module):
    """Wraps SurfaceDinov2Net in FP16 for DirectML, optionally anti-alias pooling 448->224 for drop-in DLL compat."""

    def __init__(self, core: SurfaceDinov2Net, export_pbr_side: int):
        super().__init__()
        self.core = core.half()
        self.pool_to_224 = (core.pbr_side == 448 and export_pbr_side == 224)

    def forward(self, image):
        whole, families, pbr = self.core(image.half())
        pbr_f = pbr.float()
        if self.pool_to_224:
            pbr_f = F.avg_pool2d(pbr_f, kernel_size=2, stride=2)
        return whole.float(), families.float(), pbr_f


def _bake_pos_embed(net: SurfaceDinov2Net):
    v = net.v
    with torch.no_grad():
        grid = INPUT_SIDE // v.patch_size
        dummy_x = torch.zeros(1, grid * grid + 1, v.embed_dim, dtype=v.pos_embed.dtype, device=v.pos_embed.device)
        baked = v.interpolate_pos_encoding(dummy_x, INPUT_SIDE, INPUT_SIDE)
        v.pos_embed = nn.Parameter(baked.clone(), requires_grad=False)


def export_both_onnx(ckpt_path: pathlib.Path, out_dir: pathlib.Path, prefix: str, device: torch.device):
    """Loads best checkpoint once with zero deepcopy and exports BOTH *_224.onnx (drop-in compatible today)
    and *_448.onnx (native full-res PBR head) as self-contained FP16 ONNX files directly on GPU."""
    import onnx
    out_dir.mkdir(parents=True, exist_ok=True)
    gc.collect()
    if device.type == 'cuda':
        torch.cuda.empty_cache()

    ck = torch.load(ckpt_path, map_location='cpu', weights_only=False)
    net = SurfaceDinov2Net(ck['backbone'], pretrained=False, proj_ch=ck['proj_ch'], pbr_side=ck['pbr_side'])
    net.load_state_dict(ck['state_dict'])
    del ck
    gc.collect()

    net.eval().to(device)
    _bake_pos_embed(net)
    sides = [224, 448] if net.pbr_side == 448 else [224]
    wrapped = Fp16ExportWrapper(net, export_pbr_side=sides[0]).eval().to(device)
    del net
    gc.collect()

    dummy = torch.rand(1, 3, INPUT_SIDE, INPUT_SIDE, dtype=torch.float32, device=device)
    paths = []
    for side in sides:
        wrapped.pool_to_224 = (wrapped.core.pbr_side == 448 and side == 224)
        out_p = out_dir / f'{prefix}_{side}.onnx'
        t0 = time.time()
        print(f'[export] Exporting {out_p.name} on {device}...', flush=True)
        with torch.no_grad():
            torch.onnx.export(
                wrapped, (dummy,), str(out_p),
                input_names=['image'], output_names=['whole', 'families', 'pbr'],
                opset_version=17, do_constant_folding=True, dynamo=False,
            )
        # Consolidate external data only if torch.onnx.export actually wrote companion weight files
        exts = list(out_p.parent.glob(out_p.name + '_*'))
        if exts:
            m = onnx.load(str(out_p), load_external_data=True)
            onnx.save_model(m, str(out_p), save_as_external_data=False)
            del m
            for ext in exts:
                ext.unlink(missing_ok=True)
            gc.collect()
        sz = out_p.stat().st_size / (1024 * 1024)
        print(f'[export] {out_p.name}: {sz:.1f} MB ({time.time() - t0:.1f}s)', flush=True)
        paths.append(out_p)
    del wrapped, dummy
    gc.collect()
    if device.type == 'cuda':
        torch.cuda.empty_cache()
    return paths


# ---------------------------------------------------------------------------
# 7. Training Loop (with EMA, Layer-Wise LR Decay, Auto-Resume, Per-Domain Eval)
# ---------------------------------------------------------------------------

def _build_optimizer(net: SurfaceDinov2Net, unfreeze_blocks: int, vit_lr: float, head_lr: float):
    for p in net.v.parameters():
        p.requires_grad = False
    n_blocks = len(net.v.blocks)
    start = max(0, n_blocks - unfreeze_blocks)
    groups = []
    # Layer-wise LR decay: deeper blocks adapt gently, top blocks adapt faster
    for bi in range(start, n_blocks):
        decay = 0.88 ** (n_blocks - 1 - bi)
        params = list(net.v.blocks[bi].parameters())
        for p in params:
            p.requires_grad = True
        groups.append(dict(params=params, lr=vit_lr * decay, base=vit_lr * decay))
    for p in net.v.norm.parameters():
        p.requires_grad = True
    groups.append(dict(params=list(net.v.norm.parameters()), lr=vit_lr, base=vit_lr))
    head_params = [p for n, p in net.named_parameters() if not n.startswith('v.') and p.requires_grad]
    groups.append(dict(params=head_params, lr=head_lr, base=head_lr))
    return torch.optim.AdamW(groups, weight_decay=0.02)


@torch.no_grad()
def evaluate_by_domain(net: SurfaceDinov2Net, val_records: list[dict], device: torch.device,
                       batch_size: int = 24, max_per_bucket: int = 160) -> dict:
    net.eval()
    dtype = torch.bfloat16 if (device.type == 'cuda' and torch.cuda.get_device_capability()[0] >= 8) else torch.float16
    buckets = collections.defaultdict(list)
    for r in val_records:
        d = r['domain']
        b = 'chars' if d in ('rpai_char', 'gma_char', 'wspbr_char') else \
            'weapons_props' if d in ('wspbr_weapon', 'wspbr_prop', 'ob_weapon', 'ob_prop') else \
            'maps' if d == 'gma_map' else 'scans'
        buckets[b].append(r)

    report = {}
    all_r, all_m, all_n, all_s, all_rms_r = [], [], [], [], []
    fam_ok = fam_tot = 0
    for bname, recs in sorted(buckets.items()):
        sub = recs[:max_per_bucket]
        if not sub:
            continue
        loader = DataLoader(PackedPbrDataset(sub), batch_size=batch_size, shuffle=False, num_workers=2)
        br, bm, bn, bs, bcos, brms_r = [], [], [], [], [], []
        eval_rng = random.Random(42)
        for pack_u8, wf, fl in loader:
            batch = gpu_augment_batch(pack_u8, wf, fl, device, eval_rng, is_train=False)
            with torch.amp.autocast('cuda', dtype=dtype, enabled=device.type == 'cuda'):
                w_l, _f_l, pbr = net(batch['image'])
            pbr = pbr.float()
            ps = pbr.shape[-1]
            _res = lambda t, mode='area': t if t.shape[-1] == ps else F.interpolate(t, size=(ps, ps), mode=mode)
            r_gt, m_gt = _res(batch['rough']), _res(batch['metal'])
            sx_gt, sy_gt = _res(batch['sx']), _res(batch['sy'])
            sk_gt = _res(batch['skin'])
            hr = _res(batch['has_rgh'], 'nearest')
            hn, hm, hs = _res(batch['has_nor'], 'nearest'), _res(batch['has_met'], 'nearest'), _res(batch['has_skn'], 'nearest')
            if hr.sum() > 0:
                br.append((((pbr[:, 0:1] - r_gt).abs() * hr).sum() / hr.sum()).item())
            if hm.sum() > 0:
                bm.append((((pbr[:, 1:2] - m_gt).abs() * hm).sum() / hm.sum()).item())
            if hn.sum() > 0:
                n_mae = (((pbr[:, 2:3] - sx_gt).abs() + (pbr[:, 3:4] - sy_gt).abs()) * 0.5 * hn).sum() / hn.sum()
                bn.append(n_mae.item())
                np_v = F.normalize(torch.cat([pbr[:, 2:4], torch.ones_like(pbr[:, 0:1])], dim=1), dim=1)
                ng_v = F.normalize(torch.cat([sx_gt, sy_gt, torch.ones_like(sx_gt)], dim=1), dim=1)
                bcos.append((((np_v * ng_v).sum(dim=1, keepdim=True) * hn).sum() / hn.sum()).item())
                gt_r = torch.sqrt((((sx_gt ** 2 + sy_gt ** 2) * hn).sum() / hn.sum()).clamp_min(1e-6))
                pr_r = torch.sqrt((((pbr[:, 2:3] ** 2 + pbr[:, 3:4] ** 2) * hn).sum() / hn.sum()).clamp_min(1e-6))
                if gt_r.item() > 0.05:
                    brms_r.append(float((pr_r / gt_r).item()))
            if hs.sum() > 0:
                bs.append((((pbr[:, 5:6] - sk_gt).abs() * hs).sum() / hs.sum()).item())
            valid = batch['whole_fam'] >= 0
            if valid.any():
                fam_ok += int((w_l[valid].argmax(1) == batch['whole_fam'][valid]).sum())
                fam_tot += int(valid.sum())
        report[bname] = dict(
            n=len(sub),
            r_mae=round(float(np.mean(br)) if br else 0.0, 4),
            m_mae=round(float(np.mean(bm)) if bm else 0.0, 4),
            n_mae=round(float(np.mean(bn)) if bn else 0.0, 4),
            n_cos=round(float(np.mean(bcos)) if bcos else 0.0, 4),
            n_rms_ratio=round(float(np.mean(brms_r)) if brms_r else 0.0, 3),
            skin_mae=round(float(np.mean(bs)) if bs else 0.0, 4),
        )
        all_r.extend(br); all_m.extend(bm); all_n.extend(bn); all_s.extend(bs); all_rms_r.extend(brms_r)
    report['overall'] = dict(
        val_acc=round(fam_ok / max(fam_tot, 1), 4),
        r_mae=round(float(np.mean(all_r)) if all_r else 1.0, 4),
        m_mae=round(float(np.mean(all_m)) if all_m else 1.0, 4),
        n_mae=round(float(np.mean(all_n)) if all_n else 1.0, 4),
        n_rms_ratio=round(float(np.mean(all_rms_r)) if all_rms_r else 0.0, 3),
        skin_mae=round(float(np.mean(all_s)) if all_s else 1.0, 4),
    )
    net.train()
    return report


def train_one_model(tag: str, backbone: str, proj_ch: int, pbr_side: int, unfreeze_blocks: int,
                    train_recs: list[dict], val_recs: list[dict], ckpt_dir: pathlib.Path,
                    device: torch.device, max_steps: int, batch_size: int, vit_lr: float, head_lr: float,
                    distill_sampler: DistillChunkSampler | None = None, seed: int = 42,
                    eval_every: int = 400, save_every: int = 400, workers: int = 6,
                    init_from: pathlib.Path | None = None) -> SurfaceDinov2Net:
    rank, world = _ddp_rank(), _ddp_world()
    is_main = (rank == 0)
    if is_main:
        ckpt_dir.mkdir(parents=True, exist_ok=True)
    _barrier()
    last_ckpt = ckpt_dir / f'{tag}_last.pt'
    best_ckpt = ckpt_dir / f'{tag}_best.pt'

    # Scale LR gently by sqrt(world_size) for multi-GPU DDP (standard ViT/AdamW rule)
    lr_scale = math.sqrt(world) if world > 1 else 1.0
    if is_main:
        print(f'\n========== TRAINING {tag.upper()} ({backbone}, proj={proj_ch}, pbr={pbr_side}, unfreeze={unfreeze_blocks}, world={world}, gbs={batch_size*world}) ==========', flush=True)
    # Download torch.hub weights on rank 0 first so other ranks never race on cache zip extraction
    if is_main:
        raw_net = SurfaceDinov2Net(backbone, pretrained=True, proj_ch=proj_ch, pbr_side=pbr_side).to(device)
    _barrier()
    if not is_main:
        raw_net = SurfaceDinov2Net(backbone, pretrained=True, proj_ch=proj_ch, pbr_side=pbr_side).to(device)
    _barrier()

    if not last_ckpt.is_file() and init_from is not None and init_from.is_file():
        if is_main:
            print(f'[{tag}] Warm-starting weights from {init_from}...', flush=True)
        ik = torch.load(init_from, map_location=device, weights_only=False)
        raw_net.load_state_dict(ik['state_dict'])
        del ik

    ema = copy.deepcopy(raw_net).eval() if is_main else None
    if ema is not None:
        for p in ema.parameters():
            p.requires_grad = False

    opt = _build_optimizer(raw_net, unfreeze_blocks=unfreeze_blocks, vit_lr=vit_lr * lr_scale, head_lr=head_lr * lr_scale)
    step = 0
    best_score = 1e9

    if last_ckpt.is_file():
        if is_main:
            print(f'[{tag}] Resuming from {last_ckpt}...', flush=True)
        ck = torch.load(last_ckpt, map_location=device, weights_only=False)
        raw_net.load_state_dict(ck['state_dict'])
        if is_main and ema is not None and 'ema_state_dict' in ck:
            ema.load_state_dict(ck['ema_state_dict'])
        if 'opt' in ck:
            opt.load_state_dict(ck['opt'])
        step = int(ck.get('step', 0))
        best_score = float(ck.get('best_score', 1e9))
        if is_main:
            print(f'[{tag}] Resumed at step {step}/{max_steps} (best_score={best_score:.4f})', flush=True)

    if step >= max_steps:
        if best_ckpt.is_file():
            bk = torch.load(best_ckpt, map_location='cpu', weights_only=False)
            raw_net.load_state_dict(bk['state_dict'])
        return raw_net

    net: nn.Module = DDP(raw_net, device_ids=[device.index], output_device=device.index, find_unused_parameters=False) if world > 1 else raw_net

    ds = PackedPbrDataset(train_recs)
    weights = _build_domain_weights(train_recs)
    gen = torch.Generator().manual_seed(seed + 1009 * rank + step)
    sampler = WeightedRandomSampler(weights, num_samples=max_steps * batch_size + batch_size * 4, replacement=True, generator=gen)
    loader = DataLoader(ds, batch_size=batch_size, sampler=sampler, num_workers=workers,
                        pin_memory=True, drop_last=True, persistent_workers=(workers > 0))

    dtype = torch.bfloat16 if (device.type == 'cuda' and torch.cuda.get_device_capability()[0] >= 8) else torch.float16
    rng = random.Random(seed + step + 997 * rank)
    t0 = time.time()
    net.train()

    for pack_u8, wf, fl in loader:
        if step >= max_steps:
            break
        progress = step / max(max_steps, 1)
        warm = min(1.0, (step + 1) / max(min(250, max_steps // 10), 1))
        cos_f = 0.5 + 0.5 * math.cos(math.pi * progress)
        for pg in opt.param_groups:
            pg['lr'] = pg['base'] * warm * cos_f + 1e-6

        batch = gpu_augment_batch(pack_u8, wf, fl, device, rng, is_train=True)
        opt.zero_grad(set_to_none=True)

        use_distill = (distill_sampler is not None and distill_sampler.available() and (step % 3 == 0))
        sync_ctx = net.no_sync() if (world > 1 and use_distill) else contextlib.nullcontext()
        with sync_ctx:
            with torch.amp.autocast('cuda', dtype=dtype, enabled=device.type == 'cuda'):
                w_l, f_l, pbr = net(batch['image'])
            loss, st = compute_strong_pbr_loss(w_l.float(), f_l.float(), pbr.float(), batch)
            loss.backward()

        # Optional Model B -> Model A distillation step on unlabeled real GMod textures (every 3rd step)
        if use_distill:
            d_imgs, t_w, t_f, t_p = distill_sampler.next_batch(max(4, batch_size // 2), device)
            with torch.amp.autocast('cuda', dtype=dtype, enabled=device.type == 'cuda'):
                sw, sf, sp = net(d_imgs)
            d_loss = compute_distill_loss(sw.float(), sf.float(), sp.float(), t_w, t_f, t_p)
            (0.40 * d_loss).backward()

        torch.nn.utils.clip_grad_norm_(raw_net.parameters(), 2.0)
        opt.step()

        # EMA update on rank 0 (0.996 decay after warmup)
        if is_main and ema is not None:
            ema_decay = min(0.996, (step + 1) / (step + 10))
            with torch.no_grad():
                for pe, p in zip(ema.parameters(), raw_net.parameters()):
                    pe.mul_(ema_decay).add_(p.data, alpha=1.0 - ema_decay)

        step += 1
        if is_main and (step == 1 or step % 50 == 0):
            mins = (time.time() - t0) / 60.0
            print(f"[{tag} {step:5d}/{max_steps} | {mins:5.1f}m] tot={st['tot']:.3f} r={st['r']:.3f} m={st['m']:.3f} "
                  f"n={st['n']:.3f} nr={st['nr']:.3f} h={st['h']:.3f} s={st['s']:.3f} fam={st['fam']:.2f}", flush=True)

        if step % eval_every == 0 or step == max_steps:
            if is_main and ema is not None:
                ev = evaluate_by_domain(ema, val_recs, device, batch_size=max(8, batch_size))
                ov = ev['overall']
                score = (ov['r_mae'] + 1.2 * ov['m_mae'] + 0.7 * ov['n_mae'] +
                         0.20 * abs(1.0 - ov.get('n_rms_ratio', 0.0)) + 0.6 * ov['skin_mae'] - 0.12 * ov['val_acc'])
                print(f'[{tag} EVAL @{step}] overall={ov} | score={score:.4f}', flush=True)
                for bk, bv in ev.items():
                    if bk != 'overall':
                        print(f'    {bk:14s}: {bv}', flush=True)
                if score < best_score:
                    best_score = score
                    torch.save(dict(backbone=backbone, proj_ch=proj_ch, pbr_side=pbr_side, step=step,
                                    best_score=best_score, val=ev, state_dict=ema.state_dict()), best_ckpt)
                    print(f'  -> NEW BEST saved: {best_ckpt.name} (score={best_score:.4f})', flush=True)
            _barrier()

        if step % save_every == 0 or step == max_steps:
            if is_main and ema is not None:
                torch.save(dict(backbone=backbone, proj_ch=proj_ch, pbr_side=pbr_side, step=step,
                                best_score=best_score, state_dict=raw_net.state_dict(),
                                ema_state_dict=ema.state_dict(), opt=opt.state_dict()), last_ckpt)
            _barrier()

    if best_ckpt.is_file():
        bk = torch.load(best_ckpt, map_location='cpu', weights_only=False)
        raw_net.load_state_dict(bk['state_dict'])
    return raw_net


# ---------------------------------------------------------------------------
# 8. Visual Contact Sheet Comparison (Model A vs Model B vs GT)
# ---------------------------------------------------------------------------

@torch.no_grad()
def save_comparison_sheet(net_a: SurfaceDinov2Net | None, net_b: SurfaceDinov2Net | None,
                          val_recs: list[dict], out_png: pathlib.Path, device: torch.device, count: int = 12):
    """Renders side-by-side contact sheet: Albedo | GT (R,M,N) | Model A (R,M,N,Skin) | Model B (R,M,N,Skin)."""
    picks = []
    for dom in ('rpai_char', 'gma_char', 'wspbr_weapon', 'ob_weapon', 'gma_map', 'cc0'):
        cands = [r for r in val_recs if r['domain'] == dom]
        picks.extend(cands[:2])
    picks = picks[:count]
    if not picks:
        return
    tile = 192
    cols = 4 + (4 if net_a is not None else 0) + (4 if net_b is not None else 0)
    canvas = Image.new('RGB', (tile * cols, tile * len(picks)), (20, 20, 20))
    dtype = torch.bfloat16 if (device.type == 'cuda' and torch.cuda.get_device_capability()[0] >= 8) else torch.float16

    def _norm_vis(sx, sy):
        v = np.stack([sx, sy, np.ones_like(sx)], axis=-1)
        v /= np.maximum(np.linalg.norm(v, axis=-1, keepdims=True), 1e-5)
        return np.clip((v * 0.5 + 0.5) * 255.0, 0, 255).astype(np.uint8)

    def _gray_vis(g):
        u = np.clip(g * 255.0, 0, 255).astype(np.uint8)
        return np.stack([u, u, u], axis=-1)

    ds = PackedPbrDataset(picks)
    for row, r in enumerate(picks):
        pack_u8, _, _ = ds[row]
        alb = pack_u8[0:3].numpy().transpose(1, 2, 0)
        sx_g = (pack_u8[3].numpy().astype(np.float32) - 127.5) / 42.5
        sy_g = (pack_u8[4].numpy().astype(np.float32) - 127.5) / 42.5
        r_g = pack_u8[5].numpy().astype(np.float32) / 255.0
        m_g = pack_u8[6].numpy().astype(np.float32) / 255.0

        imgs_row = [alb, _gray_vis(r_g), _gray_vis(m_g), _norm_vis(sx_g, sy_g)]
        x_in = pack_u8[0:3].unsqueeze(0).to(device).float() / 255.0
        for model in (net_a, net_b):
            if model is None:
                continue
            model.eval()
            with torch.amp.autocast('cuda', dtype=dtype, enabled=device.type == 'cuda'):
                _, _, pbr = model(x_in)
            p = pbr[0].float().cpu().numpy()
            imgs_row.extend([_gray_vis(p[0]), _gray_vis(p[1]), _norm_vis(p[2], p[3]), _gray_vis(p[5])])

        for c_idx, arr in enumerate(imgs_row):
            im = Image.fromarray(arr, 'RGB').resize((tile, tile), Image.BILINEAR)
            canvas.paste(im, (c_idx * tile, row * tile))
    out_png.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(out_png)
    print(f'[eval] Saved side-by-side contact sheet -> {out_png}', flush=True)


def main():
    ap = argparse.ArgumentParser(description='Colab A100 trainer for Surface PBR v2 (Model B ViT-L + Distilled Model A ViT-B).')
    ap.add_argument('--drive-dir', required=True, help='Folder holding packed .tar/.zip files and receiving exported checkpoints/ONNX.')
    ap.add_argument('--work-dir', required=True, help='Fast local SSD scratch directory (e.g. /content/pbr_work or out/tmp/smoke_a100).')
    ap.add_argument('--stages', default='all', choices=['all', 'prep', 'model_b', 'distill', 'model_a', 'eval'])
    ap.add_argument('--skip-cloud', action='store_true', help='Use only local packed datasets (for fast local smoke tests).')
    ap.add_argument('--max-cc0-per-fam', type=int, default=220)
    ap.add_argument('--max-matsynth', type=int, default=3500)
    ap.add_argument('--max-objaverse', type=int, default=8000)
    ap.add_argument('--steps-b', type=int, default=6500, help='Training steps for Model B (ViT-L).')
    ap.add_argument('--steps-a', type=int, default=6500, help='Training steps for Model A (Distilled ViT-B).')
    ap.add_argument('--batch-b', type=int, default=24)
    ap.add_argument('--batch-a', type=int, default=32)
    ap.add_argument('--distill-max', type=int, default=28000)
    ap.add_argument('--workers', type=int, default=6)
    ap.add_argument('--pbr-side', type=int, default=448, choices=[224, 448])
    ap.add_argument('--eval-every', type=int, default=500)
    ap.add_argument('--seed', type=int, default=42)
    ap.add_argument('--init-from-dir', default='', help='Optional directory of existing *_best.pt checkpoints to warm-start fine-tuning.')
    ap.add_argument('--ckpt-subdir', default='checkpoints', help='Subfolder inside --drive-dir for checkpoints.')
    ap.add_argument('--export-subdir', default='exports', help='Subfolder inside --drive-dir for ONNX exports & reports.')
    ap.add_argument('--distill-subdir', default='distill_cache', help='Subfolder inside --work-dir for distillation cache.')
    ap.add_argument('--lr-mult', type=float, default=1.0, help='Global LR multiplier (e.g. 0.55 for fine-tuning from converged checkpoints).')
    args = ap.parse_args()

    torch.backends.cuda.matmul.allow_tf32 = True
    torch.backends.cudnn.allow_tf32 = True
    torch.backends.cudnn.benchmark = True

    world_env = int(os.environ.get('WORLD_SIZE', '1'))
    local_rank = int(os.environ.get('LOCAL_RANK', '0'))
    if world_env > 1 and torch.cuda.is_available():
        torch.cuda.set_device(local_rank)
        dist.init_process_group(backend='nccl', timeout=datetime.timedelta(minutes=30))
        device = torch.device(f'cuda:{local_rank}')
    else:
        device = torch.device('cuda' if torch.cuda.is_available() else 'cpu')

    drive = pathlib.Path(args.drive_dir)
    work = pathlib.Path(args.work_dir)
    if _is_main():
        work.mkdir(parents=True, exist_ok=True)
    _barrier()
    out_models = drive / args.export_subdir
    ckpt_dir = drive / args.ckpt_subdir
    init_dir = pathlib.Path(args.init_from_dir) if args.init_from_dir else None
    if _is_main():
        gpu_nm = torch.cuda.get_device_name(device) if device.type == 'cuda' else 'CPU'
        print(f'[init] Device={device} ({gpu_nm}) | world_size={_ddp_world()} | ckpt={ckpt_dir.name} | export={out_models.name} | lr_mult={args.lr_mult}', flush=True)

    # 1. Gather ALL local + cloud PBR datasets (rank 0 unpacks/fetches first, then all ranks load manifests)
    def _load_all_recs():
        recs = []
        recs.extend(_unpack_tar_shard(drive / 'rpai_chars.tar', work / 'rpai_chars'))
        recs.extend(_unpack_tar_shard(drive / 'gma_chars.tar', work / 'gma_chars'))
        recs.extend(_unpack_tar_shard(drive / 'gma_maps.tar', work / 'gma_maps'))
        recs.extend(_unpack_wspbr_zip(drive / 'wspbr.zip', work / 'wspbr'))
        if not args.skip_cloud:
            recs.extend(_fetch_cloud_cc0(work / 'cloud_cc0', max_per_family=args.max_cc0_per_fam))
            recs.extend(_fetch_cloud_matsynth(work / 'cloud_matsynth', max_items=args.max_matsynth))
            recs.extend(_fetch_cloud_objaverse(work / 'cloud_objaverse', max_items=args.max_objaverse))
        return recs

    if _is_main():
        all_recs = _load_all_recs()
    _barrier()
    if not _is_main():
        all_recs = _load_all_recs()
    _barrier()

    assert len(all_recs) >= 16, f'Not enough training samples found in {drive} ({len(all_recs)})'
    train_recs = [r for r in all_recs if not r.get('held')]
    val_recs = [r for r in all_recs if r.get('held')]
    if len(val_recs) < 4:
        val_recs = all_recs[:max(4, len(all_recs) // 10)]
        train_recs = all_recs[len(val_recs):]

    dom_counts = collections.Counter(r['domain'] for r in all_recs)
    if _is_main():
        print(f'[data] Total paired PBR samples: {len(all_recs)} (train={len(train_recs)}, held_val={len(val_recs)})', flush=True)
        print(f'[data] By domain: {dict(dom_counts)}', flush=True)
    if args.stages == 'prep':
        if dist.is_available() and dist.is_initialized():
            dist.destroy_process_group()
        return

    net_b = None
    net_a = None
    distill_dir = work / args.distill_subdir
    unlabeled_zips = [drive / z for z in ('corpus256.zip', 'stock256.zip', 'ws256.zip') if (drive / z).is_file()]

    # Stage 1: Model B (DINOv2-ViT-L/14-reg)
    if args.stages in ('all', 'model_b'):
        net_b = train_one_model(
            tag='model_b_vitl', backbone='dinov2_vitl14_reg', proj_ch=256, pbr_side=args.pbr_side,
            unfreeze_blocks=14, train_recs=train_recs, val_recs=val_recs, ckpt_dir=ckpt_dir,
            device=device, max_steps=args.steps_b, batch_size=args.batch_b,
            vit_lr=2.5e-5 * args.lr_mult, head_lr=3.5e-4 * args.lr_mult, distill_sampler=None, seed=args.seed,
            eval_every=args.eval_every, save_every=args.eval_every, workers=args.workers,
            init_from=(init_dir / 'model_b_vitl_best.pt') if init_dir else None,
        )
        del net_b
        net_b = None
        gc.collect()
        if device.type == 'cuda':
            torch.cuda.empty_cache()
        if _is_main():
            export_both_onnx(ckpt_dir / 'model_b_vitl_best.pt', out_models, 'rtx_surface_gpu_B_vitl', device)
        _barrier()

    # Stage 2: Teacher Distillation Cache from Model B -> 37k real GMod textures
    if args.stages in ('all', 'distill') and unlabeled_zips:
        if net_b is None:
            bk = torch.load(ckpt_dir / 'model_b_vitl_best.pt', map_location=device, weights_only=False)
            net_b = SurfaceDinov2Net(bk['backbone'], pretrained=False, proj_ch=bk['proj_ch'], pbr_side=bk['pbr_side']).to(device)
            net_b.load_state_dict(bk['state_dict'])
        generate_teacher_distill_cache(net_b, unlabeled_zips, distill_dir, device,
                                       batch_size=max(16, args.batch_b * 2), max_images=args.distill_max)

    # Free Model B VRAM before training Model A
    if net_b is not None:
        del net_b
        net_b = None
        gc.collect()
        if device.type == 'cuda':
            torch.cuda.empty_cache()
    _barrier()

    # Stage 3: Model A (DINOv2-ViT-B/14-reg, all 12 blocks unfrozen + ViT-L distillation!)
    if args.stages in ('all', 'model_a'):
        d_sampler = DistillChunkSampler(distill_dir, seed=args.seed + 7 + 997 * _ddp_rank()) if distill_dir.is_dir() else None
        net_a = train_one_model(
            tag='model_a_vitb', backbone='dinov2_vitb14_reg', proj_ch=224, pbr_side=args.pbr_side,
            unfreeze_blocks=12, train_recs=train_recs, val_recs=val_recs, ckpt_dir=ckpt_dir,
            device=device, max_steps=args.steps_a, batch_size=args.batch_a,
            vit_lr=3.5e-5 * args.lr_mult, head_lr=4.5e-4 * args.lr_mult, distill_sampler=d_sampler, seed=args.seed + 1,
            eval_every=args.eval_every, save_every=args.eval_every, workers=args.workers,
            init_from=(init_dir / 'model_a_vitb_best.pt') if init_dir else None,
        )
        del net_a
        net_a = None
        gc.collect()
        if device.type == 'cuda':
            torch.cuda.empty_cache()
        if _is_main():
            export_both_onnx(ckpt_dir / 'model_a_vitb_best.pt', out_models, 'rtx_surface_gpu_A_vitb', device)
        _barrier()

    # Stage 4: Side-by-Side Comparison Report + Visual Contact Sheets (rank 0)
    if args.stages in ('all', 'eval'):
        if _is_main():
            if net_a is None and (ckpt_dir / 'model_a_vitb_best.pt').is_file():
                ak = torch.load(ckpt_dir / 'model_a_vitb_best.pt', map_location=device, weights_only=False)
                net_a = SurfaceDinov2Net(ak['backbone'], pretrained=False, proj_ch=ak['proj_ch'], pbr_side=ak['pbr_side']).to(device)
                net_a.load_state_dict(ak['state_dict'])
            if net_b is None and (ckpt_dir / 'model_b_vitl_best.pt').is_file():
                bk = torch.load(ckpt_dir / 'model_b_vitl_best.pt', map_location=device, weights_only=False)
                net_b = SurfaceDinov2Net(bk['backbone'], pretrained=False, proj_ch=bk['proj_ch'], pbr_side=bk['pbr_side']).to(device)
                net_b.load_state_dict(bk['state_dict'])
            cmp = {}
            if net_a is not None:
                net_a.to(device)
                cmp['model_a_vitb'] = evaluate_by_domain(net_a, val_recs, device, batch_size=16)
            if net_b is not None:
                net_b.to(device)
                cmp['model_b_vitl'] = evaluate_by_domain(net_b, val_recs, device, batch_size=16)
            (out_models / 'comparison_report.json').write_text(json.dumps(cmp, indent=2), encoding='utf-8')
            print('\n=== FINAL SIDE-BY-SIDE HELD-OUT COMPARISON ===', flush=True)
            print(json.dumps(cmp, indent=2), flush=True)
            save_comparison_sheet(net_a, net_b, val_recs, out_models / 'comparison_A_vs_B.png', device)
        _barrier()

    if dist.is_available() and dist.is_initialized():
        dist.destroy_process_group()


if __name__ == '__main__':
    main()
