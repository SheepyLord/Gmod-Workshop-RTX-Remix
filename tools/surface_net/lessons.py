"""What the teachers and the small network learn from, put together.

Materials with measured metal and roughness: scans (CC0, MatSynth), atlases of models (Objaverse) and game textures of
add-ons that bring PBR maps of their own. And game pictures with a family from a review or from plain names: reviewed
remasters, the stock game and the Workshop.
"""
import argparse
import io
import json
import os
import re
import zipfile
from concurrent.futures import ThreadPoolExecutor

import numpy as np
import torch
from PIL import Image

import common
from common import FAM, GAME, ID, K, MATSYNTH_LICENCES, OBJAVERSE_LICENCES, RULE, fam_scan

# MatSynth's category -> family
MS = {'ceramic': 'tile', 'concrete': 'concrete', 'fabric': 'fabric', 'ground': 'ground', 'leather': 'leather',
      'marble': 'marble', 'metal': 'metal', 'plaster': 'plaster', 'plastic': 'plastic', 'stone': 'stone',
      'terracotta': 'tile', 'wood': 'wood'}


def add_paths(parser):
    """The arguments that say where the inputs are."""
    parser.add_argument('--scans', default='/content/cc0', help='folder of the CC0 scans')
    parser.add_argument('--scan-list', default='/content/cc0.json')
    parser.add_argument('--pbr', default='/dev/shm/pbr', help="folder of MatSynth's and the models' materials")
    parser.add_argument('--reviewed', default='/content/corpus256.zip', help='archive of reviewed textures')
    parser.add_argument('--stock', default='/content/stock256.zip', help='archive of stock textures')
    parser.add_argument('--workshop', default='/content/ws256.zip', help='archive of Workshop textures')
    parser.add_argument('--workshop-pbr', default='/content/wspbr.zip', help="archive of add-ons' own PBR maps")


class Mats:
    """Files of 512x512x7 on disk or in memory, read as they are asked for."""

    def __init__(s, paths):
        s.p = paths
        s.ex = ThreadPoolExecutor(24)

    def __len__(s):
        return len(s.p)

    def __call__(s, ids):
        loaded = s.ex.map(lambda i: np.load(s.p[i]), ids.tolist())
        return torch.from_numpy(np.stack(list(loaded))).to(common.dev, non_blocking=True)


def workshop_pbr(archive, folder):
    """Unpacks the add-ons' maps once into the materials' seven channels.

    Returns the files, the kinds of thing they are on, and whether each metal mask says something.
    """
    d = folder + '/ws'
    os.makedirs(d, exist_ok=True)
    with zipfile.ZipFile(archive) as z:
        index = json.loads(z.read('index.json'))

    def one(k):
        f = '%s/%s.npy' % (d, k)
        if not os.path.exists(f):
            z2 = zipfile.ZipFile(archive)

            def g(t):
                picture = Image.open(io.BytesIO(z2.read('%s_%s.jpg' % (k, t))))
                return np.asarray(picture.convert('RGB' if t != 'm' else 'L'))

            c, n, m = g('c'), g('n').astype(np.float32), g('m')
            # "n": the normal's x and y, and the roughness in blue
            x = n[..., 0] / 127.5 - 1
            y = n[..., 1] / 127.5 - 1
            w = np.sqrt(np.clip(1 - x * x - y * y, .01, 1))
            o = np.zeros((512, 512, 7), np.uint8)
            o[..., :3] = c
            o[..., 3] = np.clip(x / w * 42.5 + 127.5, 0, 255)
            o[..., 4] = np.clip(y / w * 42.5 + 127.5, 0, 255)
            o[..., 5] = np.clip(n[..., 2], 0, 255)
            o[..., 6] = m
            np.save(f, o)
        return f

    with ThreadPoolExecutor(32) as ex:
        F = list(ex.map(one, index))

    def says(f):
        # a mask that is white all over is no mask; some add-ons have such ones
        m = np.load(f)[..., 6].astype(np.float32)
        return bool(m.std() > 14 or m.mean() < 24)

    with ThreadPoolExecutor(32) as ex:
        H = list(ex.map(says, F))
    return F, [v['kind'] for v in index.values()], H


def held_by_name(name, one_in):
    return sum(map(ord, name)) % one_in == 0


def materials(paths):
    """Returns the materials, their families (-1: none), whether their metal is known, whether held out, and their
    group: 0 materials, 1 props, 2 weapons, 3 add-ons' own (already game pictures).
    """
    P = []
    fam = []
    hasM = []
    hold = []
    grp = []

    def take(path, family, metal, held, group):
        P.append(path)
        fam.append(family)
        hasM.append(metal)
        hold.append(held)
        grp.append(group)

    with open(paths.scan_list) as fh:
        scans = json.load(fh)
    for m in scans:
        f = None if m['kind'] == 'model' else fam_scan(re.sub(r'^(acg|ph)_', '', m['name']), m['cat'])
        if not f and m['kind'] != 'model':
            continue
        take('%s/%s.npy' % (paths.scans, m['name']), ID[f] if f else -1,
             bool(m['metal'] or (f not in (None, 'metal', 'painted'))), held_by_name(m['name'], 10),
             0 if m['kind'] != 'model' else 1)

    matsynth = []
    if os.path.exists(paths.pbr + '/ms.json'):
        with open(paths.pbr + '/ms.json') as fh:
            matsynth = json.load(fh)
    for m in matsynth:
        # an older list may hold materials that nothing may be made from
        if (m.get('licence') or '') not in MATSYNTH_LICENCES:
            continue
        c = m['cat'].split('|')[0].lower()
        f = MS.get(c)
        g = fam_scan(re.sub('^ms_', '', m['name']), '')
        # where the name says more than the dataset's category, the name counts
        if g and (f is None or (f in ('metal',) and g == 'painted')
                  or (f == 'stone' and g in ('brick', 'stone', 'concrete')) or (f == 'wood' and g == 'wood')):
            f = g
        take('%s/%s.npy' % (paths.pbr, m['name']), ID[f] if f else -1, True, held_by_name(m['name'], 10), 0)

    with open(paths.pbr + '/ob.json') as fh:
        objects = json.load(fh)
    objects = [m for m in objects if (m.get('licence') or '') in OBJAVERSE_LICENCES]
    cache = paths.pbr + '/obstat.json'
    C = {}
    if os.path.exists(cache):
        with open(cache) as fh:
            C = json.load(fh)

    def stat(n):
        """The filled share of an atlas, and mean and deviation of its metal there."""
        if n not in C:
            a = np.load('%s/%s.npy' % (paths.pbr, n), mmap_mode='r')[::4, ::4]
            v = (a[..., :3].max(2) > 7) | (a[..., 5] > 7)
            q = a[..., 6][v]
            C[n] = [float(v.mean()), float(q.mean()) if v.any() else 0., float(q.std()) if v.any() else 0.]
        return C[n]

    with ThreadPoolExecutor(48) as ex:
        T = list(ex.map(lambda m: stat(m['name']), objects))
    with open(cache, 'w') as fh:
        json.dump(C, fh)
    # the others are nothing but empty space
    for m, t in [(m, t) for m, t in zip(objects, T) if t[0] > .25]:
        # a metal value that is in between and nearly the same everywhere is not taken as known
        take('%s/%s.npy' % (paths.pbr, m['name']), -1, not (t[2] < 5 and 20 < t[1] < 235),
             held_by_name(m['name'], 40), 2 if m['cat'] == 'weapons-military' else 1)

    F, kinds, H = workshop_pbr(paths.workshop_pbr, paths.pbr)
    print('add-ons own maps', len(F), 'with a metal mask that says something', sum(H), flush=True)
    for f, k in zip(F, H):
        take(f, -1, k, int(os.path.basename(f)[:-4]) % 12 == 0, 3)

    def t(x):
        return torch.tensor(x, device=common.dev)

    return Mats(P), t(fam), t(hasM), t(hold), t(grp)


def pictures(path, keep):
    """The pictures of an archive whose index entry passes keep(), at 256x256, and those entries."""
    z = zipfile.ZipFile(path)
    index = json.loads(z.read('index.json'))
    G = [(k, v) for k, v in index.items() if keep(v)]
    packed = [z.read(k + '.jpg') for k, _ in G]
    with ThreadPoolExecutor(48) as ex:
        A = list(ex.map(lambda b: np.asarray(Image.open(io.BytesIO(b)).convert('RGB').resize((256, 256))), packed))
    return torch.from_numpy(np.stack(A)), [v for _, v in G]


def games(paths):
    """Returns the game pictures (reviewed, stock, Workshop), their families (-1: none), weights, held-out flags
    and kinds (0 world, 1 prop or vehicle, 2 weapon), and the number of reviewed ones.
    """
    plain = ('Places', 'Substances', 'Folders')
    Y, V = pictures(paths.reviewed, lambda v: min(v['w'], v['h']) >= 64)
    y = [ID.get(GAME.get(v['cls']), -1) for v in V]
    w = [1. if v['world'] else .6 for v in V]
    te = [v['held'] for v in V]
    kind = [0 if v['world'] else 1 for v in V]

    A, U = pictures(paths.stock, lambda v: min(v['w'], v['h']) >= 32)
    y += [ID.get(RULE.get(v['cls']), -1) if v['frm'] in plain or (v['frm'] == 'prop' and v['world']) else -1
          for v in U]
    w += [.35 if v['frm'] == 'prop' else .7 for v in U]
    te += [False] * len(U)
    kind += [0 if v['world'] else 1 for v in U]

    B, W = pictures(paths.workshop, lambda v: min(v['w'], v['h']) >= 64)

    def signature(t):
        return torch.nn.functional.avg_pool2d(t.float().permute(0, 3, 1, 2), 32).flatten(1).to(common.dev)

    # a Workshop picture that looks like one of a held-out map is left out
    held = signature(Y[torch.tensor(te[:len(Y)])])
    near = torch.cat([torch.cdist(signature(b), held).min(1).values for b in B.split(2000)]).cpu()
    ok = near > 60
    print('Workshop pictures', len(B), 'of them like a held-out one', int((~ok).sum()), flush=True)
    B = B[ok]
    W = [v for v, k in zip(W, ok.tolist()) if k]
    y += [ID.get(RULE.get(v['cls']), -1) if v['frm'] in plain else -1 for v in W]
    w += [.4 if v['world'] else .3 for v in W]
    te += [False] * len(W)
    kind += [dict(map=0, prop=1, weapon=2, vehicle=1)[v['kind']] for v in W]

    def t(x):
        return torch.tensor(x, device=common.dev)

    return torch.cat([Y, A, B]), t(y), t(w), t(te), t(kind), len(V)


def main(paths):
    X, fam, hasM, hold, grp = materials(paths)
    print('materials', len(X), 'by group', torch.bincount(grp).tolist(), 'with a family', int((fam >= 0).sum()),
          'held', int(hold.sum()))
    print({f: int((fam == i).sum()) for i, f in enumerate(FAM[:K])})
    Y, yf, wt, te, kind, n = games(paths)
    print('pictures', len(Y), 'by kind', torch.bincount(kind).tolist(), 'with a family', int((yf >= 0).sum()),
          'held', int(te.sum()))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='Put the lessons together and count them.')
    add_paths(parser)
    main(parser.parse_args())
