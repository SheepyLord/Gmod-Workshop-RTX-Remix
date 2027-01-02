"""Packs local authored RTX Remix PBR assets into compact, deduplicated .tar shards for Colab A100 training.

Ingests four complementary local sources (all passed via CLI flags; no hardcoded user paths):
  1. rpai character workspaces (generated.json + uncompressed source albedo + octahedral RG8 normal +
     roughness + metallic + pixel-exact UV semantic class masks recovered from masks/*_classes.png).
  2. Workshop RTX .gma packs (streaming DDS directly from GMAD archives and nested .usdz archives,
     decoding Remix's 45-degree rotated hemispherical octahedral normals accurately).
  3. Loose local Remix mods on disk (e.g. ai_pbr, !hl2_pbr_rtx_shipped_2k).
  4. Optional pre-built archives (wspbr.zip, corpus256.zip, stock256.zip, ws256.zip) copied/referenced
     alongside the generated shards in the upload bundle.

Every sample is stored as 448x448 compact files inside uncompressed .tar shards:
  - <id>_a.jpg : RGB albedo (JPEG q=94)
  - <id>_p.png : lossless RGB [sx_enc, sy_enc, rough]
  - <id>_q.png : lossless RGB [metal, height, fam_u8 (0..17 or 255=ignore)]
plus a per-shard manifest.json recording provenance, domain, zero-leakage held-out flags, and quality stats.
"""
import argparse
import concurrent.futures as cf
import hashlib
import io
import json
import os
import pathlib
import random
import re
import shutil
import struct
import sys
import tarfile
import time
import zipfile

import numpy as np
from PIL import Image

Image.MAX_IMAGE_PIXELS = None

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1] / 'surface_net'))
import common  # noqa: E402
import dataset as ds_v2  # noqa: E402

S = 448
ID = common.ID
FAM = common.FAM
IGNORE_FAM = 255

# Exact RGB palette used by rpai/uvmask.py preview() (blended as 0.55 * palette + 0.45 * albedo)
RPAI_PALETTE = {
    'default': (128, 128, 128),
    'cloth': (70, 130, 220),
    'stockings': (150, 110, 230),
    'leather': (140, 80, 40),
    'rubber': (230, 60, 160),
    'hair': (240, 200, 60),
    'skin': (250, 170, 140),
    'mouth': (220, 60, 60),
    'face': (255, 220, 200),
    'lash': (60, 30, 20),
    'nail': (255, 120, 200),
    'wet': (255, 40, 90),
    'gem': (60, 240, 240),
    'metal': (230, 230, 230),
    'sclera': (200, 255, 255),
    'eye': (40, 220, 90),
    'highlight': (255, 255, 0),
}

# Mapping from rpai semantic classes -> 18-family taxonomy ID (skin/face/eye/mouth/lash -> skin for protection!)
RPAI_TO_FAM = {
    'default': IGNORE_FAM,
    'cloth': ID['fabric'],
    'stockings': ID['fabric'],
    'leather': ID['leather'],
    'rubber': ID['plastic'],
    'hair': ID['other'],
    'skin': ID['skin'],
    'mouth': ID['skin'],
    'face': ID['skin'],
    'lash': ID['skin'],
    'nail': ID['plastic'],
    'wet': ID['other'],
    'gem': ID['other'],
    'metal': ID['metal'],
    'sclera': ID['skin'],
    'eye': ID['skin'],
    'highlight': ID['skin'],
}

_PAL_NAMES = list(RPAI_PALETTE.keys())
_PAL_RGB = np.asarray([RPAI_PALETTE[k] for k in _PAL_NAMES], dtype=np.float32)  # [17, 3]
_PAL_FAM = np.asarray([RPAI_TO_FAM[k] for k in _PAL_NAMES], dtype=np.uint8)    # [17]


def _dhash64(img_rgb: np.ndarray) -> int:
    """Computes a fast 64-bit perceptual difference hash on an RGB uint8 array for deduplication."""
    im = Image.fromarray(img_rgb).convert('L').resize((9, 8), Image.BILINEAR)
    a = np.asarray(im, np.int16)
    bits = (a[:, 1:] > a[:, :-1]).ravel()
    h = 0
    for b in bits:
        h = (h << 1) | int(b)
    return h


def _stable_held(key: str, mod: int = 10) -> bool:
    digest = hashlib.md5(key.lower().encode('utf-8', errors='ignore')).digest()
    return (digest[0] % mod) == 0


def _decode_normal_any(im_rgb: Image.Image) -> tuple[np.ndarray, np.ndarray]:
    """Decodes either Remix rotated hemisphere octahedral RG8 (B near 0) or standard DirectX tangent RGB."""
    arr = np.asarray(im_rgb.convert('RGB').resize((S, S), Image.BOX), np.float32) / 255.0
    if float(arr[..., 2].mean()) < 0.15:
        return ds_v2.decode_remix_octahedral_rgb(arr)
    # Standard DirectX tangent-space normal map RGB
    nx = arr[..., 0] * 2.0 - 1.0
    ny = arr[..., 1] * 2.0 - 1.0
    nz = np.maximum(arr[..., 2] * 2.0 - 1.0, 0.15)
    return np.clip(nx / nz, -2.5, 2.5), np.clip(ny / nz, -2.5, 2.5)


def _recover_rpai_fam_map(mask_path: pathlib.Path, alb_rgb_u8: np.ndarray) -> np.ndarray | None:
    """Inverts uvmask.preview() blend (0.55*palette + 0.45*albedo) to recover pixel-exact 18-family map."""
    if not mask_path.is_file():
        return None
    try:
        m_im = Image.open(mask_path).convert('RGB')
        w, h = m_im.size
        # Downsample first to 224 if large for fast vectorized matching, then nearest-resize to S
        tw = min(w, S)
        th = min(h, S)
        cls_rgb = np.asarray(m_im.resize((tw, th), Image.NEAREST), np.float32)
        alb_rs = np.asarray(Image.fromarray(alb_rgb_u8).resize((tw, th), Image.BILINEAR), np.float32)
        est = (cls_rgb - 0.45 * alb_rs) / 0.55  # [H, W, 3]
        # Squared distance to each of the 17 palette colors
        diff = est[:, :, None, :] - _PAL_RGB[None, None, :, :]
        dist2 = (diff * diff).sum(axis=-1)  # [H, W, 17]
        best_idx = dist2.argmin(axis=-1)
        best_d2 = dist2.min(axis=-1)
        fam = _PAL_FAM[best_idx]
        # Ignore boundary anti-aliased pixels whose recovered color is far from every palette entry
        fam = np.where(best_d2 <= (26.0 * 26.0), fam, np.uint8(IGNORE_FAM))
        if (tw, th) != (S, S):
            fam = np.asarray(Image.fromarray(fam, 'L').resize((S, S), Image.NEAREST), np.uint8)
        return fam
    except Exception:
        return None


def _guess_family_from_text(text: str, is_char: bool) -> tuple[int, bool]:
    """Returns (fam_id or IGNORE_FAM, is_known_skin_status)."""
    low = text.lower()
    if any(k in low for k in ('face', 'skin', 'mouth', 'tongue', 'teeth', 'lash', 'brow', 'sclera', 'eyeball',
                              'eye_', '_eye', 'iris', 'pupil', 'blush', 'cheek', 'body_skin',
                              '脸', '颜', '顔', '肌', '皮肤', '皮膚', '眼', '瞳', '睫', '眉', '口', '白目')):
        return ID['skin'], True
    if any(k in low for k in ('hair', 'bangs', '髪', '髮', '头发', '頭髮', '发')):
        return ID['other'], True
    if any(k in low for k in ('stocking', 'pantyhose', 'tights', 'sock', 'siwa', '丝袜', '絲襪', '袜', '襪')):
        return ID['fabric'], True
    fn = common.fam_scan(low, low)
    if fn:
        return ID[fn], True
    if any(k in low for k in ('cloth', 'dress', 'coat', 'shirt', 'skirt', 'sleeve', 'glove', 'pants', 'jacket',
                              'ribbon', 'lace', 'cape', 'scarf', '衣', '服', '裙', '裤', '袖', '帽', '带')):
        return ID['fabric'], True
    if any(k in low for k in ('gun', 'rifle', 'pistol', 'weapon', 'blade', 'sword', 'armor', 'armour',
                              'buckle', 'ring', 'gold', 'silver', 'metal', 'chain', '铁', '钢', '金属', '饰', '附件')):
        return ID['metal'], True
    if any(k in low for k in ('boot', 'shoe', 'belt', 'strap', 'leather', '鞋', '靴', '革', '皮')):
        return ID['leather'], True
    return IGNORE_FAM, (not is_char)


def _encode_sample_bytes(alb_u8: np.ndarray, sx: np.ndarray | None, sy: np.ndarray | None,
                         rough_u8: np.ndarray | None, metal_u8: np.ndarray | None,
                         height_u8: np.ndarray | None, fam_map_u8: np.ndarray) -> tuple[bytes, bytes, bytes]:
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
    p2[..., 2] = fam_map_u8

    b_a = io.BytesIO()
    Image.fromarray(alb_u8, 'RGB').save(b_a, format='JPEG', quality=94, subsampling=0)
    b_p = io.BytesIO()
    Image.fromarray(p1, 'RGB').save(b_p, format='PNG', compress_level=3)
    b_q = io.BytesIO()
    Image.fromarray(p2, 'RGB').save(b_q, format='PNG', compress_level=3)
    return b_a.getvalue(), b_p.getvalue(), b_q.getvalue()


def _tar_add_bytes(tf: tarfile.TarFile, name: str, data: bytes):
    ti = tarfile.TarInfo(name=name)
    ti.size = len(data)
    ti.mtime = 1700000000
    tf.addfile(ti, io.BytesIO(data))


def _load_rgb_u8(src) -> np.ndarray:
    im = Image.open(src)
    im.load()
    if im.mode == 'RGBA':
        # Composite transparent gutters gently over neutral gray or keep RGB directly
        im = im.convert('RGB')
    else:
        im = im.convert('RGB')
    if im.size != (S, S):
        im = im.resize((S, S), Image.BOX)
    return np.asarray(im, np.uint8)


def _load_l_u8(src) -> np.ndarray:
    im = Image.open(src)
    im.load()
    im = im.convert('L')
    if im.size != (S, S):
        im = im.resize((S, S), Image.BOX)
    return np.asarray(im, np.uint8)


def pack_rpai_chars(rpai_roots: list[pathlib.Path], out_tar: pathlib.Path, seen_hashes: set[str],
                    seen_dhashes: set[int], workers: int = 8) -> list[dict]:
    """Extracts unique character sheets from rpai work directories via generated.json + masks/*_classes.png."""
    if out_tar.is_file() and out_tar.stat().st_size > 1_000_000:
        try:
            with tarfile.open(out_tar, 'r') as tf:
                mf = tf.extractfile('manifest.json')
                if mf is not None:
                    existing = json.loads(mf.read().decode('utf-8'))
                    if len(existing) >= 100:
                        for r in existing:
                            if r.get('hash'):
                                seen_hashes.add(r['hash'])
                        print(f'[pack:rpai] Reusing {len(existing)} already-packed sheets in {out_tar.name} ({out_tar.stat().st_size / 1048576:.1f} MB)', flush=True)
                        return existing
        except Exception:
            pass

    jobs = []
    local_seen = set()
    for root in rpai_roots:
        if not root.is_dir():
            continue
        gjs = sorted(root.glob('*/generated.json'))
        for gj in gjs:
            char_key = gj.parent.name
            try:
                gen = json.loads(gj.read_text('utf-8', errors='ignore'))
            except Exception:
                continue
            for tex_hash, info in gen.items():
                if not isinstance(info, dict):
                    continue
                hk = tex_hash.upper()
                if hk in local_seen or hk in seen_hashes:
                    continue
                maps = info.get('maps') or {}
                alb = maps.get('albedo') or info.get('source') or ''
                nor = maps.get('normal') or ''
                rgh = maps.get('roughness') or ''
                met = maps.get('metallic') or ''
                if not alb or not os.path.isfile(alb):
                    continue
                if not (nor and os.path.isfile(nor)) and not (rgh and os.path.isfile(rgh)):
                    continue
                mask_p = gj.parent / 'masks' / f'{tex_hash}_classes.png'
                local_seen.add(hk)
                jobs.append((hk, char_key, alb, nor, rgh, met, mask_p, pathlib.Path(alb).stem))

    print(f'[pack:rpai] Found {len(jobs)} candidate unique rpai character sheets', flush=True)
    if not jobs:
        return []

    def process_one(job):
        hk, char_key, alb, nor, rgh, met, mask_p, stem = job
        try:
            alb_u8 = _load_rgb_u8(alb)
            if float(alb_u8.std()) < 4.0:
                return None
            dh = _dhash64(alb_u8)
            sx = sy = None
            has_nor = False
            if nor and os.path.isfile(nor):
                sx, sy = _decode_normal_any(Image.open(nor))
                has_nor = True
            rough_u8 = _load_l_u8(rgh) if (rgh and os.path.isfile(rgh)) else None
            metal_u8 = _load_l_u8(met) if (met and os.path.isfile(met)) else None
            has_met = metal_u8 is not None

            # Recover pixel-exact UV semantic mask from masks/<hash>_classes.png!
            fam_map = _recover_rpai_fam_map(mask_p, alb_u8)
            has_dense_fam = False
            has_skin_gt = False
            whole_fam = IGNORE_FAM
            if fam_map is not None and (fam_map != IGNORE_FAM).mean() > 0.05:
                has_dense_fam = True
                has_skin_gt = True
                valid = fam_map[fam_map != IGNORE_FAM]
                whole_fam = int(np.bincount(valid, minlength=len(FAM)).argmax())
            else:
                g_fam, known_skin = _guess_family_from_text(char_key + '_' + stem, is_char=True)
                whole_fam = g_fam
                has_skin_gt = known_skin
                fam_map = np.full((S, S), np.uint8(g_fam), np.uint8)

            # On pure skin/face sheets, ensure flat normal and non-metallic
            rough_mean = float(rough_u8.mean() / 255.0) if rough_u8 is not None else 0.70
            metal_frac = float((metal_u8 > 127).mean()) if metal_u8 is not None else 0.0
            norm_mag = float(np.sqrt(sx * sx + sy * sy).mean()) if has_nor else 0.0

            ba, bp, bq = _encode_sample_bytes(alb_u8, sx, sy, rough_u8, metal_u8, None, fam_map)
            rec = dict(
                id='',
                hash=hk,
                dhash=dh,
                domain='rpai_char',
                group=char_key,
                fam=int(whole_fam) if whole_fam != IGNORE_FAM else -1,
                held=_stable_held(char_key, 10),
                has_nor=has_nor,
                has_rough=(rough_u8 is not None),
                has_metal=True,  # rpai explicitly generates metallic whenever any metallic class exists; absence => 0
                has_height=False,
                has_dense_fam=has_dense_fam,
                has_skin_gt=has_skin_gt,
                rough_mean=round(rough_mean, 3),
                metal_frac=round(metal_frac, 3),
                norm_mag=round(norm_mag, 3),
            )
            return rec, ba, bp, bq
        except Exception:
            return None

    records = []
    t0 = time.time()
    with tarfile.open(out_tar, 'w') as tf:
        with cf.ThreadPoolExecutor(workers) as ex:
            for i, res in enumerate(ex.map(process_one, jobs), 1):
                if res is None:
                    continue
                rec, ba, bp, bq = res
                if rec['dhash'] in seen_dhashes:
                    continue
                seen_dhashes.add(rec['dhash'])
                seen_hashes.add(rec['hash'])
                sid = f'rp_{len(records):05d}'
                rec['id'] = sid
                del rec['dhash']
                _tar_add_bytes(tf, f'{sid}_a.jpg', ba)
                _tar_add_bytes(tf, f'{sid}_p.png', bp)
                _tar_add_bytes(tf, f'{sid}_q.png', bq)
                records.append(rec)
                if i % 200 == 0 or i == len(jobs):
                    print(f'  [rpai] {len(records)}/{i} packed in {time.time() - t0:.1f}s', flush=True)
        _tar_add_bytes(tf, 'manifest.json', json.dumps(records, indent=1).encode('utf-8'))
    print(f'[pack:rpai] Saved {len(records)} unique sheets -> {out_tar.name} ({out_tar.stat().st_size / 1048576:.1f} MB)', flush=True)
    return records


def _read_gma_index(path: pathlib.Path):
    with open(path, 'rb') as f:
        if f.read(4) != b'GMAD':
            return [], 0
        f.read(1 + 8 + 8 + 1)
        def rstr():
            b = bytearray()
            while True:
                c = f.read(1)
                if not c or c == b'\x00':
                    break
                b += c
            return b.decode('utf-8', errors='ignore')
        rstr(); rstr(); rstr()
        f.read(4)
        entries = []
        off = 0
        while True:
            raw = f.read(4)
            if len(raw) < 4:
                break
            fid = struct.unpack('<I', raw)[0]
            if fid == 0:
                break
            fn = rstr()
            sz, _crc = struct.unpack('<QI', f.read(12))
            entries.append((fn, off, sz))
            off += sz
        return entries, f.tell()


def _norm_rel(base_dir: str, rel: str) -> str:
    rel = rel.replace('\\', '/').strip()
    parts = (base_dir + '/' + rel).split('/')
    out = []
    for p in parts:
        if p in ('', '.'):
            continue
        if p == '..':
            if out:
                out.pop()
        else:
            out.append(p)
    return '/'.join(out).lower()


def _classify_gma_kind(name: str, entries: list) -> str:
    low = name.lower()
    if any(k in low for k in ('nvidia', 'runtime', 'native-loader')):
        return 'skip'
    if any(k in low for k in ('acheron', 'fu-xuan', 'march-7th', 'silver-wolf', 'genshin',
                              'resonators', 'nte ', 'gf2', 'akef', 'firtho', 'robin',
                              'guinaifen', 'evernight', 'pbr_')):
        return 'char'
    for fn, _, _ in entries[:8]:
        fl = fn.lower()
        if 'mmdhl_' in fl or '/pbr_' in fl:
            return 'char'
    return 'map'


def pack_workshop_gmas(workshop_root: pathlib.Path, out_char_tar: pathlib.Path, out_map_tar: pathlib.Path,
                       seen_hashes: set[str], seen_dhashes: set[int],
                       max_per_map: int = 480, max_maps_total: int = 7500, workers: int = 8) -> tuple[list[dict], list[dict]]:
    """Streams paired PBR DDS textures directly from Workshop RTX .gma (and nested .usdz) archives."""
    if not workshop_root.is_dir():
        return [], []

    gma_files = []
    seen_gma_names = set()
    for sub in sorted(workshop_root.iterdir()):
        if not sub.is_dir():
            continue
        for g in sorted(sub.glob('*.gma')):
            nl = g.name.lower()
            if ('rtx' not in nl and 'pbr' not in nl) or 'nvidia' in nl or 'runtime' in nl:
                continue
            # Skip exact duplicate Workshop uploads of the same GMA filename
            if nl in seen_gma_names:
                continue
            seen_gma_names.add(nl)
            gma_files.append(g)

    print(f'[pack:gma] Scanning {len(gma_files)} unique Workshop RTX/PBR .gma archives...', flush=True)

    char_recs = []
    map_recs = []
    t0 = time.time()

    with tarfile.open(out_char_tar, 'w') as tf_char, tarfile.open(out_map_tar, 'w') as tf_map:
        for gi, gp in enumerate(gma_files, 1):
            entries, dstart = _read_gma_index(gp)
            if not entries:
                continue
            kind = _classify_gma_kind(gp.name, entries)
            if kind == 'skip':
                continue
            if kind == 'map' and len(map_recs) >= max_maps_total:
                continue

            em = {fn.replace('\\', '/').lower(): (off, sz) for fn, off, sz in entries}
            usdas = [(fn, off, sz) for fn, off, sz in entries if fn.lower().endswith('.usda') and sz <= 30_000_000]
            usdz_entries = [(fn, off, sz) for fn, off, sz in entries if fn.lower().endswith('.usdz')]

            # Collect material candidates from this GMA's .usda files
            cands = []
            with open(gp, 'rb') as f:
                # Build USDZ member lookup if this GMA packs DDS inside .usdz archives
                usdz_zips = []
                usdz_map = {}  # lower basename or relpath -> (zip_idx, member_name)
                for fn_z, off_z, sz_z in usdz_entries:
                    try:
                        # Open USDZ in-place via slice or BytesIO if <= 1.2 GB (skip giant >1.2 GB to keep RAM safe)
                        if sz_z <= 1_200_000_000:
                            f.seek(dstart + off_z)
                            zobj = zipfile.ZipFile(io.BytesIO(f.read(sz_z)))
                            zidx = len(usdz_zips)
                            usdz_zips.append(zobj)
                            zbase = '/'.join(fn_z.replace('\\', '/').lower().split('/')[:-1])
                            for mn in zobj.namelist():
                                ml = mn.replace('\\', '/').lower()
                                usdz_map[ml] = (zidx, mn)
                                usdz_map[f'{zbase}/{ml}'] = (zidx, mn)
                    except Exception:
                        pass

                for fn_u, off_u, sz_u in usdas:
                    f.seek(dstart + off_u)
                    txt = f.read(sz_u).decode('utf-8', errors='ignore')
                    base_dir = '/'.join(fn_u.replace('\\', '/').lower().split('/')[:-1])
                    model_tag = pathlib.Path(fn_u).stem
                    for m in re.finditer(r'over "mat_([0-9A-Fa-f]+)"', txt):
                        h = m.group(1).upper()
                        if h in seen_hashes:
                            continue
                        blk = txt[m.end():m.end() + 2000]
                        next_over = blk.find('over "mat_')
                        if next_over != -1:
                            blk = blk[:next_over]
                        assets = dict(re.findall(r'asset inputs:(\w+)\s*=\s*@([^@]+)@', blk))
                        floats = dict(re.findall(r'float inputs:(\w+)\s*=\s*([0-9.\-]+)', blk))
                        if 'diffuse_texture' not in assets:
                            continue
                        if 'normalmap_texture' not in assets and 'reflectionroughness_texture' not in assets:
                            continue
                        ka = _norm_rel(base_dir, assets['diffuse_texture'])
                        if ka not in em and ka not in usdz_map:
                            # Try suffix match inside usdz_map (e.g. ./t/xxx.dds -> t/xxx.dds)
                            alt = assets['diffuse_texture'].lstrip('./').replace('\\', '/').lower()
                            if alt in usdz_map:
                                ka = alt
                            else:
                                continue
                        # Score priority: materials with height > metallic > normal > plain
                        prio = (4 if 'height_texture' in assets else 0) + \
                               (2 if 'metallic_texture' in assets else 0) + \
                               (1 if 'normalmap_texture' in assets else 0)
                        cands.append((prio, h, base_dir, model_tag, assets, floats))

                if not cands:
                    for z in usdz_zips:
                        z.close()
                    continue

                # Prioritize richest materials (with height/metallic/normal) and cap per map for balanced diversity
                rng = random.Random(hash(gp.name) & 0xFFFFFFFF)
                rng.shuffle(cands)
                cands.sort(key=lambda x: -x[0])
                limit = len(cands) if kind == 'char' else min(len(cands), max_per_map * 2)
                cands = cands[:limit]

                def _read_usdz_member(zi: int, mn: str) -> bytes | None:
                    try:
                        return usdz_zips[zi].read(mn)
                    except NotImplementedError:
                        # Some packed USDZ archives use Zstandard (ZIP method 93)
                        try:
                            import zstandard
                            zobj = usdz_zips[zi]
                            info = zobj.getinfo(mn)
                            if info.compress_type == 93:
                                zfp = zobj.fp
                                zfp.seek(info.header_offset)
                                lhdr = zfp.read(30)
                                fn_len, ex_len = struct.unpack('<HH', lhdr[26:30])
                                zfp.seek(info.header_offset + 30 + fn_len + ex_len)
                                raw_c = zfp.read(info.compress_size)
                                return zstandard.ZstdDecompressor().decompress(raw_c, max_output_size=max(info.file_size, 64 * 1024 * 1024))
                        except Exception:
                            return None
                        return None
                    except Exception:
                        return None

                def read_entry_bytes(key_rel: str, base_dir: str) -> bytes | None:
                    k = _norm_rel(base_dir, key_rel)
                    if k in em:
                        oo, ss = em[k]
                        f.seek(dstart + oo)
                        return f.read(ss)
                    if k in usdz_map:
                        zi, mn = usdz_map[k]
                        return _read_usdz_member(zi, mn)
                    alt = key_rel.lstrip('./').replace('\\', '/').lower()
                    if alt in usdz_map:
                        zi, mn = usdz_map[alt]
                        return _read_usdz_member(zi, mn)
                    return None

                # Pre-read raw bytes sequentially from GMA (fast disk IO!), then decode/resize in parallel
                raw_jobs = []
                seen_local_h = set()
                for _prio, h, base_dir, model_tag, assets, floats in cands:
                    if h in seen_local_h or h in seen_hashes:
                        continue
                    ba_raw = read_entry_bytes(assets['diffuse_texture'], base_dir)
                    if not ba_raw:
                        continue
                    bn_raw = read_entry_bytes(assets['normalmap_texture'], base_dir) if 'normalmap_texture' in assets else None
                    br_raw = read_entry_bytes(assets['reflectionroughness_texture'], base_dir) if 'reflectionroughness_texture' in assets else None
                    bm_raw = read_entry_bytes(assets['metallic_texture'], base_dir) if 'metallic_texture' in assets else None
                    bh_raw = read_entry_bytes(assets['height_texture'], base_dir) if 'height_texture' in assets else None
                    if bn_raw is None and br_raw is None:
                        continue
                    seen_local_h.add(h)
                    raw_jobs.append((h, model_tag, assets['diffuse_texture'], floats, ba_raw, bn_raw, br_raw, bm_raw, bh_raw))
                    if kind == 'map' and len(raw_jobs) >= max_per_map + 120:
                        break

                for z in usdz_zips:
                    z.close()

            if not raw_jobs:
                continue

            pack_slug = gp.stem
            map_held = _stable_held(pack_slug, 9) if kind == 'map' else False

            def decode_job(job):
                h, model_tag, alb_rel, floats, ba_raw, bn_raw, br_raw, bm_raw, bh_raw = job
                try:
                    alb_u8 = _load_rgb_u8(io.BytesIO(ba_raw))
                    if float(alb_u8.std()) < 4.5:
                        return None
                    dh = _dhash64(alb_u8)

                    sx = sy = None
                    has_nor = False
                    if bn_raw is not None:
                        sx, sy = _decode_normal_any(Image.open(io.BytesIO(bn_raw)))
                        has_nor = True

                    rough_u8 = None
                    has_rough = False
                    if br_raw is not None:
                        rough_u8 = _load_l_u8(io.BytesIO(br_raw))
                        has_rough = True
                    elif 'reflection_roughness_constant' in floats:
                        rv = float(np.clip(float(floats['reflection_roughness_constant']), 0.038, 1.0))
                        rough_u8 = np.full((S, S), int(rv * 255.0 + 0.5), np.uint8)
                        has_rough = True

                    metal_u8 = None
                    has_metal = False
                    if bm_raw is not None:
                        metal_u8 = _load_l_u8(io.BytesIO(bm_raw))
                        has_metal = True
                    elif 'metallic_constant' in floats:
                        mv = float(np.clip(float(floats['metallic_constant']), 0.0, 1.0))
                        metal_u8 = np.full((S, S), int(mv * 255.0 + 0.5), np.uint8)
                        has_metal = True
                    elif kind == 'char':
                        # Authored character packs without metallic_texture are dielectric (metallic=0)
                        metal_u8 = np.zeros((S, S), np.uint8)
                        has_metal = True

                    height_u8 = None
                    has_height = False
                    if bh_raw is not None:
                        h_raw = _load_l_u8(io.BytesIO(bh_raw)).astype(np.float32)
                        lo, hi = float(np.percentile(h_raw, 2)), float(np.percentile(h_raw, 98))
                        if hi - lo > 3.0:
                            h_norm = np.clip((h_raw - lo) / (hi - lo) * 255.0, 0, 255).astype(np.uint8)
                            height_u8 = h_norm
                            has_height = True

                    rough_mean = float(rough_u8.mean() / 255.0) if rough_u8 is not None else 0.70
                    rough_std = float(rough_u8.std() / 255.0) if rough_u8 is not None else 0.0
                    metal_frac = float((metal_u8 > 127).mean()) if metal_u8 is not None else 0.0
                    norm_mag = float(np.sqrt(sx * sx + sy * sy).mean()) if has_nor else 0.0

                    # Quality filter: skip unconverted dummy flat maps on world packs
                    if kind == 'map' and (not has_height) and norm_mag < 0.008 and rough_std < 0.015 and (0.66 <= rough_mean <= 0.74) and metal_frac < 0.01:
                        return None

                    hint_txt = f'{pack_slug}_{model_tag}_{pathlib.Path(alb_rel).stem}'
                    fam_id, known_skin = _guess_family_from_text(hint_txt, is_char=(kind == 'char'))
                    # On map packs, real world surfaces are guaranteed non-skin
                    if kind == 'map':
                        known_skin = True
                        if fam_id == ID['skin']:
                            fam_id = IGNORE_FAM
                    fam_map = np.full((S, S), np.uint8(fam_id), np.uint8)

                    ba, bp, bq = _encode_sample_bytes(alb_u8, sx, sy, rough_u8, metal_u8, height_u8, fam_map)
                    rec = dict(
                        id='',
                        hash=h,
                        dhash=dh,
                        domain='gma_char' if kind == 'char' else 'gma_map',
                        group=model_tag if kind == 'char' else pack_slug,
                        fam=int(fam_id) if fam_id != IGNORE_FAM else -1,
                        held=_stable_held(model_tag, 10) if kind == 'char' else map_held,
                        has_nor=has_nor,
                        has_rough=has_rough,
                        has_metal=has_metal,
                        has_height=has_height,
                        has_dense_fam=False,
                        has_skin_gt=known_skin,
                        rough_mean=round(rough_mean, 3),
                        metal_frac=round(metal_frac, 3),
                        norm_mag=round(norm_mag, 3),
                    )
                    return rec, ba, bp, bq
                except Exception:
                    return None

            kept_here = 0
            with cf.ThreadPoolExecutor(workers) as ex:
                for res in ex.map(decode_job, raw_jobs):
                    if res is None:
                        continue
                    rec, ba, bp, bq = res
                    if rec['dhash'] in seen_dhashes:
                        continue
                    if kind == 'map' and (kept_here >= max_per_map or len(map_recs) >= max_maps_total):
                        continue
                    seen_dhashes.add(rec['dhash'])
                    seen_hashes.add(rec['hash'])
                    del rec['dhash']
                    if kind == 'char':
                        sid = f'gc_{len(char_recs):05d}'
                        rec['id'] = sid
                        _tar_add_bytes(tf_char, f'{sid}_a.jpg', ba)
                        _tar_add_bytes(tf_char, f'{sid}_p.png', bp)
                        _tar_add_bytes(tf_char, f'{sid}_q.png', bq)
                        char_recs.append(rec)
                    else:
                        sid = f'gm_{len(map_recs):05d}'
                        rec['id'] = sid
                        _tar_add_bytes(tf_map, f'{sid}_a.jpg', ba)
                        _tar_add_bytes(tf_map, f'{sid}_p.png', bp)
                        _tar_add_bytes(tf_map, f'{sid}_q.png', bq)
                        map_recs.append(rec)
                    kept_here += 1

            print(f'  [{gi:2d}/{len(gma_files)}] {kind:4s} {pack_slug[:38]:38s} -> +{kept_here:4d} '
                  f'(tot char={len(char_recs)}, map={len(map_recs)}, {time.time() - t0:.0f}s)', flush=True)

        _tar_add_bytes(tf_char, 'manifest.json', json.dumps(char_recs, indent=1).encode('utf-8'))
        _tar_add_bytes(tf_map, 'manifest.json', json.dumps(map_recs, indent=1).encode('utf-8'))

    print(f'[pack:gma] Saved {len(char_recs)} char -> {out_char_tar.name} ({out_char_tar.stat().st_size / 1048576:.1f} MB) | '
          f'{len(map_recs)} map -> {out_map_tar.name} ({out_map_tar.stat().st_size / 1048576:.1f} MB)', flush=True)
    return char_recs, map_recs


def main():
    ap = argparse.ArgumentParser(description='Pack local Remix PBR datasets for Colab A100 training.')
    ap.add_argument('--out-dir', required=True, help='Output directory under out/tmp/ for the upload bundle.')
    ap.add_argument('--rpai-roots', nargs='*', default=[], help='Paths to rpai work directories containing <char>/generated.json.')
    ap.add_argument('--workshop-root', default='', help='Steam Workshop 4000 directory containing RTX .gma packs.')
    ap.add_argument('--extra-zips', nargs='*', default=[], help='Optional existing training zips (wspbr.zip, corpus256.zip, stock256.zip, ws256.zip) to copy into the bundle.')
    ap.add_argument('--max-per-map', type=int, default=450, help='Maximum deduplicated materials per map .gma pack.')
    ap.add_argument('--max-maps-total', type=int, default=7500, help='Maximum total map materials across all map .gma packs.')
    ap.add_argument('--workers', type=int, default=8)
    args = ap.parse_args()

    out_dir = pathlib.Path(args.out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    seen_hashes: set[str] = set()
    seen_dhashes: set[int] = set()

    t0 = time.time()
    rpai_recs = pack_rpai_chars([pathlib.Path(p) for p in args.rpai_roots], out_dir / 'rpai_chars.tar',
                                seen_hashes, seen_dhashes, workers=args.workers)
    char_recs, map_recs = pack_workshop_gmas(pathlib.Path(args.workshop_root),
                                             out_dir / 'gma_chars.tar', out_dir / 'gma_maps.tar',
                                             seen_hashes, seen_dhashes,
                                             max_per_map=args.max_per_map,
                                             max_maps_total=args.max_maps_total,
                                             workers=args.workers) if args.workshop_root else ([], [])

    copied = []
    for z in args.extra_zips:
        zp = pathlib.Path(z)
        if zp.is_file():
            dst = out_dir / zp.name
            if not dst.is_file() or dst.stat().st_size != zp.stat().st_size:
                print(f'[pack:copy] Copying {zp.name} ({zp.stat().st_size / 1048576:.1f} MB)...', flush=True)
                shutil.copy2(zp, dst)
            copied.append(zp.name)

    def summarize(recs):
        if not recs:
            return {}
        return dict(
            count=len(recs),
            held=sum(1 for r in recs if r['held']),
            with_nor=sum(1 for r in recs if r['has_nor']),
            with_rough=sum(1 for r in recs if r['has_rough']),
            with_metal=sum(1 for r in recs if r['has_metal']),
            with_height=sum(1 for r in recs if r['has_height']),
            with_dense_fam=sum(1 for r in recs if r['has_dense_fam']),
            rough_mean=round(float(np.mean([r['rough_mean'] for r in recs])), 3),
            metal_active=sum(1 for r in recs if r['metal_frac'] > 0.05),
            norm_mean=round(float(np.mean([r['norm_mag'] for r in recs if r['has_nor']] or [0.0])), 3),
        )

    summary = dict(
        rpai_chars=summarize(rpai_recs),
        gma_chars=summarize(char_recs),
        gma_maps=summarize(map_recs),
        extra_zips=copied,
        total_local_paired=len(rpai_recs) + len(char_recs) + len(map_recs),
        elapsed_sec=round(time.time() - t0, 1),
    )
    (out_dir / 'pack_summary.json').write_text(json.dumps(summary, indent=2), encoding='utf-8')
    print('\n=== PACK SUMMARY ===', flush=True)
    print(json.dumps(summary, indent=2), flush=True)
    tot_mb = sum(p.stat().st_size for p in out_dir.iterdir() if p.is_file()) / 1048576
    print(f'Total upload bundle size in {out_dir}: {tot_mb:.1f} MB ({tot_mb / 1024:.2f} GB)', flush=True)


if __name__ == '__main__':
    main()
