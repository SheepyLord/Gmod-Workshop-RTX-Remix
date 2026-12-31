"""Fetches material scans with measured roughness and keeps each as 512x512x7 uint8.

cc0: the CC0 scans of ambientCG and Poly Haven (1K). matsynth: of the MatSynth dataset (Vecchio and Deschaintre 2024)
the materials that did not come from those two sites.

Channels: colour (3), slopes of the DirectX normal map (2, 127.5 = 0, 42.5 a unit), roughness, metal.
"""
import argparse
import concurrent.futures as cf
import io
import json
import os
import re
import time
import zipfile

import numpy as np
import requests
from PIL import Image

S = 512
UA = {'User-Agent': 'pbr-map-research/1.0'}
MATSYNTH = 'https://huggingface.co/datasets/gvecchio/MatSynth/resolve/main/data/'
MATSYNTH_LIST = 'https://huggingface.co/api/datasets/gvecchio/MatSynth/tree/main/data?limit=1000'


def get(u, js=False, tries=4):
    for k in range(tries):
        try:
            r = requests.get(u, headers=UA, timeout=60)
            if r.status_code == 200:
                return r.json() if js else r.content
        except Exception:
            pass
        time.sleep(1.5 * (k + 1))


def log(*a):
    print(*a, flush=True)


def img(b, mode):
    return np.asarray(Image.open(io.BytesIO(b)).convert(mode).resize((S, S), Image.BOX), np.float32)


def pack(out, name, cat, col, nor, rough, metal, gl=False, kind='tex'):
    """Saves one scan and returns its entry in the list."""
    o = np.zeros((S, S, 7), np.uint8)
    o[..., :3] = np.clip(col + .5, 0, 255)
    if nor is not None:
        n = nor / 127.5 - 1
        z = np.maximum(n[..., 2], .1)
        sy = n[..., 1] / z
        o[..., 3] = np.clip(n[..., 0] / z * 42.5 + 127.5, 0, 255)
        # OpenGL normal maps point the other way in y
        o[..., 4] = np.clip((-sy if gl else sy) * 42.5 + 127.5, 0, 255)
    else:
        o[..., 3:5] = 127
    o[..., 5] = np.clip(rough + .5, 0, 255) if rough is not None else 0
    o[..., 6] = np.clip(metal + .5, 0, 255) if metal is not None else 0
    safe = re.sub(r'\W', '_', name)
    np.save('%s/%s.npy' % (out, safe), o)
    return dict(name=safe, cat=cat, kind=kind, rough=rough is not None, nor=nor is not None, metal=metal is not None)


def acg(out, a):
    """One ambientCG material: its entry, None when it lacks maps, or the error as text."""
    try:
        d = a['downloadFolders']['default']['downloadFiletypeCategories']['zip']['downloads']
        found = ([x for x in d if x['attribute'] == '1K-JPG']
                 or [x for x in d if x['attribute'].startswith('1K')])
        if not found:
            return None
        z = zipfile.ZipFile(io.BytesIO(get(found[0].get('fullDownloadPath') or found[0]['downloadLink'])))
        f = {re.sub(r'.*_', '', n.rsplit('.', 1)[0]).lower(): n
             for n in z.namelist() if n.lower().endswith(('.jpg', '.png'))}
        if 'color' not in f or 'roughness' not in f:
            return None
        n = f.get('normaldx') or f.get('normalgl')
        return pack(out,
                    'acg_' + a['assetId'],
                    a.get('displayCategory') or re.sub(r'\d.*', '', a['assetId']),
                    img(z.read(f['color']), 'RGB'),
                    img(z.read(n), 'RGB') if n else None,
                    img(z.read(f['roughness']), 'L'),
                    img(z.read(f['metalness']), 'L') if 'metalness' in f else None,
                    gl='normaldx' not in f)
    except Exception as e:
        return 'acg %s %r' % (a.get('assetId'), e)


def ph(out, t):
    """One Poly Haven asset, with the same answers as acg()."""
    i, info, kind = t
    try:
        f = get('https://api.polyhaven.com/files/' + i, True)
        low = {k.lower(): v for k, v in f.items()}

        def u(*n):
            for k in n:
                v = low.get(k)
                if v and '1k' in v:
                    e = v['1k']
                    e = e.get('jpg') or e.get('png')
                    if e:
                        return e['url']

        c = u('diffuse', 'diff', 'col_01', 'coll1', 'color', 'col 01', 'coll 1')
        r = u('rough', 'roughness')
        arm = u('arm')
        n = u('nor_dx')
        g = u('nor_gl')
        m = u('metal', 'metallic', 'metalness')
        if not c or not (r or arm):
            return None
        R = img(get(r), 'L') if r else None
        Mt = img(get(m), 'L') if m else None
        if R is None or (Mt is None and arm):
            # "arm" packs occlusion, roughness and metal into one picture
            A = img(get(arm), 'RGB')
            R = A[..., 1] if R is None else R
            Mt = A[..., 2] if Mt is None else Mt
        return pack(out,
                    'ph_' + i,
                    '|'.join(info.get('categories', []) + info.get('tags', [])[:12]),
                    img(get(c), 'RGB'),
                    img(get(n or g), 'RGB') if (n or g) else None,
                    R,
                    Mt,
                    gl=not n,
                    kind=kind)
    except Exception as e:
        return 'ph %s %r' % (i, e)


def save(M, path):
    with open(path, 'w') as f:
        json.dump(M, f)


def cc0(out, list_path, jobs_at_once):
    os.makedirs(out, exist_ok=True)
    t0 = time.time()
    M = []
    bad = 0
    A = []
    while True:
        j = get('https://ambientcg.com/api/v2/full_json?type=Material&sort=Alphabet&limit=100&offset=%d'
                '&include=downloadData,displayData,tagData' % len(A), True)
        if not j or not j.get('foundAssets'):
            break
        A += j['foundAssets']
        if len(j['foundAssets']) < 100:
            break
    textures = get('https://api.polyhaven.com/assets?type=textures', True) or {}
    models = get('https://api.polyhaven.com/assets?type=models', True) or {}
    P = [(k, v, 'tex') for k, v in textures.items()] + [(k, v, 'model') for k, v in models.items()]
    log('ambientCG', len(A), 'Poly Haven', len(P), round(time.time() - t0))
    jobs = [(acg, a) for a in A] + [(ph, p) for p in P]
    with cf.ThreadPoolExecutor(jobs_at_once) as ex:
        F = [ex.submit(f, out, a) for f, a in jobs]
        for k, r in enumerate(cf.as_completed(F)):
            r = r.result()
            if isinstance(r, dict):
                M.append(r)
            else:
                bad += 1
                if isinstance(r, str) and bad < 12:
                    log(r)
            if k % 200 == 0:
                log(k, 'of', len(F), 'kept', len(M), 'left out', bad, '%.0f s' % (time.time() - t0))
                save(M, list_path)
    save(M, list_path)
    log('DONE', len(M), '%.0f s' % (time.time() - t0))


def matsynth_img(c, mode):
    """A picture of a dataset row at 512x512; 16 bit grey is brought to 8 bits first."""
    Image.MAX_IMAGE_PIXELS = None
    i = Image.open(io.BytesIO(c['bytes']))
    if i.mode in ('I;16', 'I'):
        i = Image.fromarray((np.asarray(i).astype(np.float32) / 257).clip(0, 255).astype(np.uint8))
    i = i.convert(mode)
    i = i.reduce(max(1, i.width // 1024))
    return np.asarray(i.resize((S, S), Image.BOX), np.float32)


def wanted(metadata):
    """Whether a material of MatSynth is taken: cc0() has not got it already."""
    return not re.search('ambient ?cg|poly ?haven', (metadata.get('source') or '').lower())


def whole(path):
    """Whether this material is here already, all of it."""
    return os.path.exists(path) and os.path.getsize(path) == 128 + S * S * 7


def read_shard(k, out):
    """One try at one file of the dataset: an entry for every material kept, and errors as text."""
    import fsspec
    import pyarrow.parquet as pq

    found = []
    try:
        # one lookup: the address behind it serves every piece, and lookups are limited
        r = requests.get(MATSYNTH + k, headers=dict(UA, Range='bytes=0-0'), timeout=60)
        f = fsspec.filesystem('http').open(r.url, 'rb', block_size=2**25,
                                           size=int(r.headers['Content-Range'].split('/')[1]))
        p = pq.ParquetFile(f)
        for g in range(p.num_row_groups):
            t = p.read_row_group(g, columns=['name', 'category', 'metadata']).to_pylist()
            keep = [i for i, r in enumerate(t) if wanted(r['metadata'])]
            if not keep:
                continue
            m = None
            for i in keep:
                try:
                    r = t[i]
                    name = 'ms_' + re.sub(r'\W', '_', r['name'])[:80]
                    if not whole('%s/%s.npy' % (out, name)):
                        if m is None:
                            m = p.read_row_group(g, columns=['basecolor', 'metallic', 'normal', 'roughness'])
                        q = m.slice(i, 1).to_pylist()[0]
                        o = np.zeros((S, S, 7), np.uint8)
                        o[..., :3] = matsynth_img(q['basecolor'], 'RGB')
                        n = matsynth_img(q['normal'], 'RGB') / 127.5 - 1
                        z = np.maximum(n[..., 2], .1)
                        o[..., 3] = np.clip(n[..., 0] / z * 42.5 + 127.5, 0, 255)
                        o[..., 4] = np.clip(-n[..., 1] / z * 42.5 + 127.5, 0, 255)
                        o[..., 5] = matsynth_img(q['roughness'], 'L')
                        o[..., 6] = matsynth_img(q['metallic'], 'L')
                        np.save('%s/%s.npy' % (out, name), o)
                    d = r['metadata']
                    cat = str(d.get('category') or r['category']) + '|' + '|'.join((d.get('tags') or [])[:12])
                    found.append(dict(name=name, cat=cat, kind='tex', rough=True, nor=True, metal=True,
                                      licence=d.get('license'), authors=d.get('authors'), source=d.get('source'),
                                      link=d.get('link')))
                except Exception as e:
                    found.append('row %r' % e)
    except Exception as e:
        found.append('%s %r' % (k, e))
    return found


def shard(k, out):
    """One file of the dataset, tried again up to eight times when it could not be read."""
    for t in range(8):
        r = read_shard(k, out)
        if not any(isinstance(x, str) and x.startswith(k) for x in r):
            return r
        time.sleep(10 + 15 * t)
    return r


def matsynth(out, jobs_at_once):
    os.makedirs(out, exist_ok=True)
    names = [x['path'].split('/')[-1]
             for x in requests.get(MATSYNTH_LIST, timeout=60).json() if x['path'].endswith('.parquet')]
    names = [n for n in names if n.startswith(('train', 'test'))]
    log(len(names), 'shards')
    M = []
    bad = 0
    t0 = time.time()
    with cf.ProcessPoolExecutor(jobs_at_once) as ex:
        for k, r in enumerate(cf.as_completed([ex.submit(shard, n, out) for n in names])):
            for x in r.result():
                if isinstance(x, dict):
                    M.append(x)
                else:
                    bad += 1
                    if bad < 10:
                        log(x[:200])
            if k % 20 == 0:
                log(k, 'of', len(names), 'kept', len(M), 'bad', bad, '%.0f s' % (time.time() - t0))
                save(M, out + '/ms.json')
    save(M, out + '/ms.json')
    log('DONE', len(M), '%.0f s' % (time.time() - t0))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='Fetch material scans.')
    sets = parser.add_subparsers(dest='set', required=True)
    one = sets.add_parser('cc0', help='the CC0 scans of ambientCG and Poly Haven')
    one.add_argument('--scans', default='/content/cc0', help='folder for the scans')
    one.add_argument('--scan-list', default='/content/cc0.json', help='list of the scans kept')
    one.add_argument('--jobs', type=int, default=max(40, 8 * (os.cpu_count() or 4)), help='downloads at once')
    two = sets.add_parser('matsynth', help='the MatSynth dataset')
    two.add_argument('--out', default='/dev/shm/pbr', help='folder for the materials and ms.json')
    two.add_argument('--jobs', type=int, default=40, help='processes at once')
    args = parser.parse_args()
    if args.set == 'cc0':
        cc0(args.scans, args.scan_list, args.jobs)
    else:
        matsynth(args.out, args.jobs)
