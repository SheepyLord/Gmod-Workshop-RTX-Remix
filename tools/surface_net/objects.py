"""Fetches texture atlases of 3D models that bring their own roughness and metal, as 512x512x7 uint8 like the scans.

The models are those of Objaverse 1.0 (Deitke and others 2023) that their authors put under CC-BY 4.0 or CC0, a number
of them for each kind of thing, the most liked first.
"""
import argparse
import collections
import concurrent.futures as cf
import gzip
import io
import json
import os
import random
import re
import struct
import time

import numpy as np
import requests
from PIL import Image

Image.MAX_IMAGE_PIXELS = 2**28
S = 512
B = 'https://huggingface.co/datasets/allenai/objaverse/resolve/main/'
# Objaverse's category -> how many of its models are looked at
WANT = {'weapons-military': 9000, 'furniture-home': 4500, 'electronics-gadgets': 3000, 'architecture': 3500,
        'cars-vehicles': 2500, 'science-technology': 2000, 'food-drink': 500, 'sports-fitness': 500,
        'cultural-heritage-history': 500, 'fashion-style': 700}
session = requests.Session()
session.mount('https://', requests.adapters.HTTPAdapter(pool_maxsize=200))


def get(u, js=False):
    """The bytes at u, or (js) its gzipped JSON; None when it is not to be had."""
    for k in range(7):
        try:
            r = session.get(u, timeout=90)
            if r.status_code == 200:
                b = r.content
                return json.loads(gzip.decompress(b)) if js else b
            if r.status_code == 429:
                time.sleep(20 + 20 * random.random())
            elif r.status_code in (403, 404):
                return None
        except Exception:
            pass
        time.sleep(1.5 * (k + 1))


def pick():
    """The models to look at: (category, uid, path, licence, author, title), shuffled."""
    paths = get(B + 'object-paths.json.gz', True)
    found = collections.defaultdict(list)
    with cf.ThreadPoolExecutor(24) as ex:
        for part in ex.map(lambda i: get(B + 'metadata/000-%03d.json.gz' % i, True) or {}, range(160)):
            for u, m in part.items():
                glb = (m.get('archives') or {}).get('glb') or {}
                licence = m.get('license') or ''
                if (licence not in ('by', 'cc0') or m.get('isAgeRestricted') or u not in paths
                        or (glb.get('textureCount') or 0) < 2 or (glb.get('size') or 0) > 45e6
                        or (glb.get('size') or 0) < 2e5):
                    continue
                k = [c.get('name') if isinstance(c, dict) else c for c in m.get('categories') or []]
                k = [re.sub(r'[^a-z]+', '-', (x or '').lower()).strip('-') for x in k]
                k = [re.sub('-+', '-', x.replace('-and-', '-')) for x in k]
                hit = [x for x in k if x in WANT]
                if hit:
                    user = m.get('user') or {}
                    found[hit[0]].append((m.get('likeCount') or 0, m.get('viewCount') or 0, u, paths[u], licence,
                                          (user.get('displayName') or user.get('username') or '')[:60],
                                          m.get('name', '')[:80]))
    print({k: len(v) for k, v in found.items()}, flush=True)
    out = []
    for k, v in found.items():
        v.sort(reverse=True)
        out += [(k,) + x[2:] for x in v[:WANT[k]]]
    random.Random(2).shuffle(out)
    return out


def tex(J, b, i):
    """Texture i of a glb (its JSON J and binary part b) at 512x512; under 256 pixels it is refused."""
    s = J['textures'][i]
    s = s.get('source', ((s.get('extensions') or {}).get('EXT_texture_webp') or {}).get('source'))
    v = J['bufferViews'][J['images'][s]['bufferView']]
    o = v.get('byteOffset', 0)
    im = Image.open(io.BytesIO(b[o:o + v['byteLength']]))
    if min(im.size) < 256:
        raise ValueError('small')
    im = im.convert('RGB')
    im = im.reduce(max(1, min(im.size) // 1024))
    return np.asarray(im.resize((S, S), Image.BOX), np.float32)


def obj(x, folder):
    """One model: the entries of its first two atlases worth keeping, or what went wrong as text."""
    kind, uid, path, licence, who, title = x
    out = []
    try:
        g = get(B + path)
        if not g or g[:4] != b'glTF':
            return 'none'
        n = struct.unpack('<I', g[12:16])[0]
        J = json.loads(g[20:20 + n])
        b = g[20 + n + 8:]
        seen = set()
        for j, m in enumerate(J.get('materials', [])):
            p = m.get('pbrMetallicRoughness') or {}
            c = p.get('baseColorTexture')
            r = p.get('metallicRoughnessTexture')
            if (not c or not r or m.get('alphaMode') == 'BLEND' or (c['index'], r['index']) in seen
                    or 'KHR_materials_pbrSpecularGlossiness' in (m.get('extensions') or {})):
                continue
            seen.add((c['index'], r['index']))
            try:
                factor = np.asarray((p.get('baseColorFactor') or [1, 1, 1, 1])[:3], np.float32)**(1 / 2.2)
                C = tex(J, b, c['index']) * factor
                R = tex(J, b, r['index'])
                o = np.zeros((S, S, 7), np.uint8)
                ro = np.clip(R[..., 1] * p.get('roughnessFactor', 1), 0, 255)
                me = np.clip(R[..., 2] * p.get('metallicFactor', 1), 0, 255)
                # nothing to learn from one flat value
                if C.std() < 6 or (ro.std() < 3 and me.std() < 3):
                    continue
                o[..., :3] = np.clip(C + .5, 0, 255)
                o[..., 3:5] = 127
                if m.get('normalTexture'):
                    q = tex(J, b, m['normalTexture']['index']) / 127.5 - 1
                    z = np.maximum(q[..., 2], .1)
                    o[..., 3] = np.clip(q[..., 0] / z * 42.5 + 127.5, 0, 255)
                    o[..., 4] = np.clip(-q[..., 1] / z * 42.5 + 127.5, 0, 255)
                o[..., 5] = ro + .5
                o[..., 6] = me + .5
                name = 'ob_%s_%d' % (uid, j)
                np.save('%s/%s.npy' % (folder, name), o)
                out.append(dict(name=name, cat=kind, kind='model', rough=True, nor=bool(m.get('normalTexture')),
                                metal=True, licence=licence, authors=[who], source='objaverse', link=uid,
                                title=title, share=float((me > 127).mean())))
                if len(out) >= 2:
                    break
            except Exception:
                pass
    except Exception as e:
        return '%r' % e
    return out


def save(M, folder):
    with open(folder + '/ob.json', 'w') as f:
        json.dump(M, f)


def main(folder, jobs):
    os.makedirs(folder, exist_ok=True)
    t0 = time.time()
    X = pick()
    print(len(X), 'to look at %.0f s' % (time.time() - t0), flush=True)
    M = []
    bad = collections.Counter()
    with cf.ThreadPoolExecutor(jobs) as ex:
        F = [ex.submit(obj, x, folder) for x in X]
        for k, r in enumerate(cf.as_completed(F)):
            r = r.result()
            if isinstance(r, list):
                M.extend(r)
            else:
                bad.update([r[:40]])
            if k % 500 == 0:
                print(k, 'of', len(F), 'kept', len(M), dict(bad.most_common(3)), '%.0f s' % (time.time() - t0),
                      flush=True)
                save(M, folder)
    save(M, folder)
    print('DONE', len(M), collections.Counter(m['cat'] for m in M), '%.0f s' % (time.time() - t0), flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='Fetch texture atlases of 3D models.')
    parser.add_argument('--out', default='/dev/shm/pbr', help='folder for the atlases and ob.json')
    parser.add_argument('--jobs', type=int, default=90, help='downloads at once')
    args = parser.parse_args()
    main(args.out, args.jobs)
