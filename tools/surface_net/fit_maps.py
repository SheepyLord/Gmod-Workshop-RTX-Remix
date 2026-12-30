"""Fits from where on the network's metal counts and how much of its roughness is taken, on held-out materials.

gather (on the training machine) keeps held-out materials with their own roughness and metal, as the converter would
see them. fit (on a PC with the converter's source) runs the converter on them (convert_tool.cpp) and fits the numbers.
"""
import argparse
import io
import json
import os
import random
import re
import subprocess
import zipfile

import numpy as np
import torch
import torch.nn.functional as F
from PIL import Image

import common
import lessons
import weighing
from common import FAM, degrade

# at most this many held-out materials of each group: scans, props, weapons, add-ons' own
MOST = (260, 260, 260, 400)
GROUPS = ('scans', 'props', 'weapons', 'add-ons')
# family -> the converter's class; a family that is not here gets "gear"
CLS = dict(metal='metal', painted='painted metal', wood='wood', concrete='concrete', asphalt='asphalt', brick='brick',
           stone='rock', ground='ground', plaster='plaster', tile='tile', marble='marble', fabric='fabric',
           leather='leather', paper='paper', plastic='plastic', foliage='foliage')
FIRST_RULE = (.08, .22, .3, .5)  # spreadSure, spreadUnsure, down, up of the first network


def gather(paths, out):
    """Writes out: the pictures, their index and truth.npy (roughness, metal and filled share at 64x64)."""
    dev = common.dev
    X, fam, hasM, hold, grp = lessons.materials(paths)
    torch.manual_seed(5)
    rnd = random.Random(5)
    z = zipfile.ZipFile(out, 'w', zipfile.ZIP_STORED)
    index = []
    T = []
    for k, most in enumerate(MOST):
        ids = torch.nonzero(hold & (grp == k))[:, 0]
        n0 = len(ids)
        ids = ids[torch.randperm(n0, device=dev)[:most]]
        for part in ids.split(26):
            b = X(part).float().permute(0, 3, 1, 2)
            rgb = F.interpolate(b[:, :3] / 255, size=(256, 256), mode='area')
            s = F.interpolate((b[:, 3:5] - 127.5) / 42.5, size=(256, 256), mode='area')
            ro = b[:, 5:6] / 255
            me = b[:, 6:7] / 255
            v = (~((b[:, :3].amax(1, keepdim=True) < 8) & (b[:, 5:6] < 8))).float()
            if k != 3:  # the add-ons' textures are game pictures already
                rgb = degrade(rgb, s, rnd)

            def P(t):
                return (F.avg_pool2d(t, 8)[:, 0].clamp(0, 1) * 255).round().byte().cpu().numpy()

            T.append(np.stack([P(ro), P(me), P(v)], 1))
            a = (rgb.clamp(0, 1) * 255).round().byte().permute(0, 2, 3, 1).cpu().numpy()
            for i, j in enumerate(part.tolist()):
                o = io.BytesIO()
                Image.fromarray(a[i]).save(o, 'JPEG', quality=94, subsampling=0)
                z.writestr('%d.jpg' % len(index), o.getvalue())
                index.append(dict(group=k, fam=int(fam[j]), metal=bool(hasM[j])))
        print(k, n0, 'held out,', len(ids), 'taken', flush=True)
    o = io.BytesIO()
    np.save(o, np.concatenate(T))
    z.writestr('truth.npy', o.getvalue())
    z.writestr('index.json', json.dumps(index))
    z.close()
    print('CALIB', len(index))


def classes(header, index):
    """For each material the number of the converter's class, and that class's lowest roughness."""
    with open(header, encoding='utf-8') as f:
        text = f.read()
    records = [(m[1], float(m[2]), float(m[3]))
               for m in re.finditer(r'\{"([\w ]+)",\s*([.\d]+)f,\s*([.\d]+)f,', text)]
    names = [r[0] for r in records]
    # The numbers are the order of the enumeration: a name that is read over would shift all that follow.
    body = re.search(r'enum class Class[^{]*\{(.*?)\}', text, re.S)[1]
    known = [n.strip() for n in re.sub(r'//.*', '', body).split(',') if n.strip()]
    if known[-1] != 'Count' or len(known) - 1 != len(names) or known[names.index('gear')] != 'Gear':
        raise SystemExit('%s: %d classes, %d recipes read' % (header, len(known) - 1, len(names)))

    def number(f):
        return names.index(CLS.get(FAM[f], 'gear') if f >= 0 else 'gear')

    cls = np.array([number(i['fam']) for i in index])
    return cls, np.array([records[c][1] for c in cls])


def smoothstep(x, a, b):
    u = np.clip((x - a) / (b - a), 0, 1)
    return u * u * (3 - 2 * u)


def fit(net, out, calib, header, tool, work, threads):
    """Prints what the fitted numbers give and writes net with them to out (if given).

    Files in work: calib.raw (the pictures, made once), calib.cls, calib.bin and fit_tmp.dat.
    """
    z = zipfile.ZipFile(calib)
    index = json.loads(z.read('index.json'))
    T = np.load(io.BytesIO(z.read('truth.npy'))).astype(np.float32) / 255
    grp = np.array([i['group'] for i in index])
    hasM = np.array([i['metal'] for i in index])
    n = len(index)
    cls, low = classes(header, index)

    def inside(name):
        return os.path.join(work, name)

    if not os.path.exists(inside('calib.raw')):
        with open(inside('calib.raw'), 'wb') as f:
            f.write(b''.join(
                np.asarray(Image.open(io.BytesIO(z.read('%d.jpg' % k))).convert('RGB')
                           .resize((512, 512), Image.BILINEAR)).tobytes()
                for k in range(n)))
    with open(net, 'rb') as f:
        held, own = weighing.read(f.read())
    base = dict(own or {})
    # For the run the network's metal is never taken, and its sureness is written so that the spread follows from it.
    with open(inside('fit_tmp.dat'), 'wb') as f:
        f.write(weighing.write(held, dict(base, metalFrom=2, spreadSure=.001, spreadUnsure=1.99)))
    with open(inside('calib.cls'), 'wb') as f:
        f.write(bytes(int(c) for c in cls))
    r = subprocess.run([tool, inside('calib.raw'), inside('fit_tmp.dat'), inside('calib.bin'), inside('calib.cls'),
                        str(threads)], capture_output=True, text=True)
    if r.returncode != 0:
        raise SystemExit('the converter tool failed: %d %s' % (r.returncode, r.stderr))

    # O: roughness and metal of the recipe alone, the network's metal, roughness and sureness, and what the
    # converter makes of all of it; 64x64, brought to 32x32 as the truth is
    O = np.fromfile(inside('calib.bin'), np.float32).reshape(n, 7, 64, 64)
    O = O.reshape(n, 7, 32, 2, 32, 2).mean((3, 5))
    side = T.shape[-1]
    t32 = T if side == 32 else T.reshape(n, 3, 32, side // 32, 32, side // 32).mean((3, 5))
    R, M, V = t32[:, 0], t32[:, 1], t32[:, 2] > .9
    y = np.clip(1 - O[:, 4], 0, 1)
    spread = .001 + 1.989 * (.5 - np.sin(np.arcsin(1 - 2 * y) / 3))

    def rough(q, s=slice(None)):
        """The roughness the converter would give with q = (spreadSure, spreadUnsure, down, up).

        It moves the level around a texel and leaves the fine pattern; a cell here is 16 texels wide, so its mean is the level.
        """
        sure = 1 - smoothstep(spread[s], q[0], q[1])
        saw = np.maximum(O[s, 3], low[s][:, None, None])
        d = saw - O[s, 0]
        return O[s, 0] + d * sure * np.where(d < 0, q[2], q[3])

    def cost(p, s=slice(None)):
        """The error of each material. Too shiny by more than .12 counts three times: nothing turns glossy without evidence."""
        e = np.abs(p - R[s]) + 2 * np.maximum(R[s] - .12 - p, 0)
        v = V[s]
        return np.array([(e[i][v[i]].mean() if v[i].sum() > 30 else np.nan) for i in range(len(e))])

    def report(name, p):
        def of(k):
            return [i for i in np.where(grp == k)[0] if V[i].sum() > 30]

        print('  %-22s' % name, ' | '.join(
            '%s %.3f (too shiny %.0f %%)' % (
                GROUPS[k],
                np.nanmean([np.abs(p[i] - R[i])[V[i]].mean() for i in of(k)]),
                100 * np.mean([(p[i] < R[i] - .2)[V[i]].mean() for i in of(k)]))
            for k in range(4)))

    print('roughness error')
    report('recipe alone', O[:, 0])
    report('network alone', O[:, 3])
    report("first network's rule", rough(FIRST_RULE))
    # every group weighs what is written here, however many of it there are
    w = np.array([.6, .8, 1., 1.4]) / np.array([(grp == k).sum() for k in range(4)])
    g = np.random.default_rng(3)

    def total(q):
        return np.nansum(cost(rough(q)) * w[grp])

    best = (total(FIRST_RULE), FIRST_RULE)
    for it in range(260):
        q = np.array(best[1]) + g.normal(0, 1, 4) * [.05, .12, .15, .15] * (1 - .8 * it / 260)
        q = np.clip(q, [.01, .05, 0.01, 0.01], [1., 1.9, 1, 1])
        if q[1] < q[0] + .03:
            continue
        c = total(q)
        if c < best[0]:
            best = (c, tuple(float(x) for x in q))
    print('fitted: sure up to %.3f, nothing from %.3f, down %.2f, up %.2f; cost %.4f -> %.4f'
          % (*best[1], total(FIRST_RULE), best[0]))
    report('fitted', rough(best[1]))

    # metal: where claims on weapons and add-ons are right four times in five, no more than a tenth of the sheets have a
    # tenth of their area wrong, and the most is found. What is dark is no bare metal, so a claim needs a brightness too.
    print('metal on weapons and gear: claims at t or more where the colour is at least so bright')
    light = np.stack([
        np.asarray(Image.open(io.BytesIO(z.read('%d.jpg' % k))).convert('RGB').resize((32, 32), Image.BOX))
        for k in range(len(R))]).astype(np.float32) @ np.array([.299, .587, .114], np.float32) / 255
    around = np.pad(light, ((0, 0), (1, 1), (1, 1)), mode='edge')
    light = sum(around[:, 1 + a:33 + a, 1 + b:33 + b] for a in (-1, 0, 1) for b in (-1, 0, 1)) / 9
    gear = (grp >= 2) & hasM
    pick, most = (2., .37), 0
    for t in (.35, .4, .45, .5, .55, .6, .65):
        for bright in (.3, .35, .4, .45):
            c = smoothstep(O[:, 2], t - .1, t + .1) * smoothstep(light, bright - .08, bright + .08) > .5
            right, found, bad = [], [], []
            for k in (2, 3):
                s = gear & (grp == k)
                a, b = c[s][V[s]], (M[s] > .5)[V[s]]
                right.append((a & b).sum() / max(a.sum(), 1))
                found.append((a & b).sum() / max(b.sum(), 1))
                bad.append(np.mean([(c[i] & (M[i] <= .5) & V[i]).sum() > .1 * max(V[i].sum(), 1)
                                    for i in np.where(s)[0]]))
            good = min(right) >= .8 and np.mean(bad) <= .1
            if good and np.mean(found) > most:
                pick, most = (t - .1, bright), np.mean(found)
            print('  %.2f, bright %.2f:  ' % (t, bright), ' | '.join('%s P %.2f R %.2f, a tenth wrong on %.0f %%' % (
                GROUPS[k], right[k - 2], found[k - 2], 100 * bad[k - 2]) for k in (2, 3)), '*' if good else '')
    print('metalFrom %.2f, metalBright %.2f' % pick)
    numbers = dict(base, metalFrom=pick[0], metalBright=pick[1], spreadSure=best[1][0], spreadUnsure=best[1][1],
                   down=max(best[1][2], .01), up=max(best[1][3], .01))
    if out:
        with open(out, 'wb') as f:
            f.write(weighing.write(held, numbers))
        print('written', out)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description="Fit what is taken of the network's metal and roughness.")
    steps = parser.add_subparsers(dest='step', required=True)
    one = steps.add_parser('gather', help='keep held-out materials, on the training machine')
    one.add_argument('--out', default='/content/calib.zip', help='the archive, written')
    lessons.add_paths(one)
    two = steps.add_parser('fit', help='fit the numbers, on a PC')
    two.add_argument('net', help='rtx_surface_net.dat')
    two.add_argument('out', nargs='?', help='where to write it with the fitted numbers')
    two.add_argument('--calib', default='calib.zip', help="gather's archive")
    two.add_argument('--header', required=True, help="surface_class.h of the converter's source")
    two.add_argument('--tool', required=True, help='convert_tool.exe, built from convert_tool.cpp')
    two.add_argument('--work', default='.', help='folder for the files in between')
    two.add_argument('--threads', type=int, default=10)
    args = parser.parse_args()
    if args.step == 'fit':
        fit(args.net, args.out, args.calib, args.header, args.tool, args.work, args.threads)
    else:
        gather(args, args.out)
