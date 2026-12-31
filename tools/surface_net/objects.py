"""Fetches texture atlases of 3D models that bring their own roughness and metal, as 512x512x7 uint8 like the scans.

The models are those of Objaverse 1.0 (Deitke and others 2023), of every kind and under every licence: a number of them
for each kind of thing, the most liked first. Of a model only the table of contents and the textures that count are
read, not the whole file.
"""
import argparse
import collections
import concurrent.futures as cf
import gzip
import io
import json
import multiprocessing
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
# Objaverse's category -> how many of its models are looked at. All of them are here; 'none' has no category.
WANT = {'weapons-military': 9000, 'furniture-home': 4500, 'architecture': 3500, 'electronics-gadgets': 3000,
        'cars-vehicles': 2500, 'characters-creatures': 2500, 'science-technology': 2000, 'none': 1500, 'people': 900,
        'fashion-style': 700, 'nature-plants': 700, 'places-travel': 700, 'food-drink': 500, 'sports-fitness': 500,
        'cultural-heritage-history': 500, 'animals-pets': 500, 'music': 400, 'art-abstract': 300,
        'news-politics': 200}
HEAD = 1 << 17  # bytes of a file read first: nearly always all of its table of contents


def connections():
    """A session of its own: processes must not share open connections."""
    s = requests.Session()
    s.mount('https://', requests.adapters.HTTPAdapter(pool_maxsize=200))
    return s


session = connections()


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


def read(u, first, last):
    """Bytes first to last of u, and the address that they came from (it serves the next ones without another lookup).

    Hugging Face allows a number of lookups in five minutes and says how many are left: near the end this waits.
    """
    for k in range(8):
        try:
            r = session.get(u, headers={'Range': 'bytes=%d-%d' % (first, last)}, timeout=90)
            left = re.search(r'r=(\d+);t=(\d+)', (r.history[0] if r.history else r).headers.get('RateLimit', ''))
            if r.status_code in (200, 206):
                if left and int(left[1]) < 200:
                    time.sleep(int(left[2]) + 2 * random.random())
                return r.content if r.status_code == 206 else r.content[first:last + 1], r.url
            if r.status_code == 429:
                time.sleep((int(left[2]) if left else 30) + 5 * random.random())
            elif r.status_code in (403, 404, 416):
                break
        except Exception:
            pass
        time.sleep(1.5 * (k + 1))
    raise ValueError('not to be had')


def pick():
    """The models to look at: (category, uid, path, licence, author, title), shuffled."""
    paths = get(B + 'object-paths.json.gz', True)
    found = collections.defaultdict(list)
    with cf.ThreadPoolExecutor(24) as ex:
        for part in ex.map(lambda i: get(B + 'metadata/000-%03d.json.gz' % i, True) or {}, range(160)):
            for u, m in part.items():
                glb = (m.get('archives') or {}).get('glb') or {}
                licence = m.get('license') or ''
                if (u not in paths or (glb.get('textureCount') or 0) < 2 or (glb.get('size') or 0) > 12e7
                        or (glb.get('size') or 0) < 2e5):
                    continue
                k = [c.get('name') if isinstance(c, dict) else c for c in m.get('categories') or []]
                k = [re.sub(r'[^a-z]+', '-', (x or '').lower()).strip('-') for x in k]
                k = [re.sub('-+', '-', x.replace('-and-', '-')) for x in k]
                hit = [x for x in k if x in WANT] if k else ['none']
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


def tex(J, at, base, i):
    """Texture i of the glb at this address (its JSON J; its binary part begins at base) at 512x512; under 256 pixels it
    is refused.
    """
    s = J['textures'][i]
    s = s.get('source', ((s.get('extensions') or {}).get('EXT_texture_webp') or {}).get('source'))
    v = J['bufferViews'][J['images'][s]['bufferView']]
    o = base + v.get('byteOffset', 0)
    im = Image.open(io.BytesIO(read(at, o, o + v['byteLength'] - 1)[0]))
    if min(im.size) < 256:
        raise ValueError('small')
    im.draft('RGB', (2 * S, 2 * S))  # a JPEG is read at a half, a quarter or an eighth, but not smaller than this
    im = im.convert('RGB')
    im = im.reduce(max(1, min(im.size) // 1024))
    return np.asarray(im.resize((S, S), Image.BOX), np.float32)


def obj(x, folder):
    """One model: the entries of its first two atlases worth keeping, or what went wrong as text."""
    kind, uid, path, licence, who, title = x
    out = []
    try:
        head, at = read(B + path, 0, HEAD - 1)
        if head[:4] != b'glTF':
            return 'no glb'
        n = struct.unpack('<I', head[12:16])[0]
        if 20 + n > len(head):
            head += read(at, len(head), 19 + n)[0]
        J = json.loads(head[20:20 + n])
        base = 20 + n + 8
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
                R = tex(J, at, base, r['index'])
                ro = np.clip(R[..., 1] * p.get('roughnessFactor', 1), 0, 255)
                me = np.clip(R[..., 2] * p.get('metallicFactor', 1), 0, 255)
                # nothing to learn from one flat value
                if ro.std() < 3 and me.std() < 3:
                    continue
                factor = np.asarray((p.get('baseColorFactor') or [1, 1, 1, 1])[:3], np.float32)**(1 / 2.2)
                C = tex(J, at, base, c['index']) * factor
                if C.std() < 6:
                    continue
                o = np.zeros((S, S, 7), np.uint8)
                o[..., :3] = np.clip(C + .5, 0, 255)
                o[..., 3:5] = 127
                if m.get('normalTexture'):
                    q = tex(J, at, base, m['normalTexture']['index']) / 127.5 - 1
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
        return ('%r' % e)[:40]
    return out


def some(X, folder, jobs, results):
    """One process: these models, `jobs` at once; each one's answer goes into the queue."""
    global session
    session = connections()
    with cf.ThreadPoolExecutor(jobs) as ex:
        for f in cf.as_completed([ex.submit(obj, x, folder) for x in X]):
            results.put(f.result())


def save(M, folder):
    with open(folder + '/ob.part', 'w') as f:
        json.dump(M, f)
    os.replace(folder + '/ob.part', folder + '/ob.json')


def main(folder, jobs, processes):
    os.makedirs(folder, exist_ok=True)
    t0 = time.time()
    X = pick()
    print(len(X), 'to look at %.0f s' % (time.time() - t0), flush=True)
    M = []
    bad = collections.Counter()
    results = multiprocessing.Queue()
    P = [multiprocessing.Process(target=some, args=(X[i::processes], folder, jobs, results), daemon=True)
         for i in range(processes)]
    for p in P:
        p.start()
    for k in range(len(X)):
        r = results.get(timeout=900)
        if isinstance(r, list):
            M.extend(r)
            bad.update(['nothing in it'] if not r else [])
        else:
            bad.update([r])
        if k % 500 == 0:
            print(k, 'of', len(X), 'kept', len(M), dict(bad.most_common(4)), '%.0f s' % (time.time() - t0), flush=True)
            save(M, folder)
    save(M, folder)
    print('DONE', len(M), collections.Counter(m['cat'] for m in M), '%.0f s' % (time.time() - t0), flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='Fetch texture atlases of 3D models.')
    parser.add_argument('--out', default='/dev/shm/pbr', help='folder for the atlases and ob.json')
    parser.add_argument('--jobs', type=int, default=30, help='downloads at once in each process')
    parser.add_argument('--processes', type=int, default=4)
    args = parser.parse_args()
    main(args.out, args.jobs, args.processes)
