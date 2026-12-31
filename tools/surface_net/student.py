"""The small network of the surface converter, taught by materials with measured maps and by the teachers' judgement
of game textures.

It is RepVGG-A0 (MIT, weights of ImageNet-1k, from timm) down to 16x16 and a way back up of our own. Each layer is
three branches while it learns (3x3, 1x1, as it is) and one 3x3 convolution once export.py has folded them.
"""
import argparse
import json
import math
import os
import queue
import random
import struct
import threading
import time
from concurrent.futures import ThreadPoolExecutor

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

import common
import lessons
from common import DOM, FAM, K, crop, degrade, feat, filled, rects, tone


class R(nn.Module):
    """Three branches (3x3, 1x1, as it is), each with its own statistics for materials and for game pictures."""

    def __init__(s, i, o, st=1):
        super().__init__()
        s.st = st
        s.id = i == o and st == 1
        s.c3 = nn.Conv2d(i, o, 3, st, 1, padding_mode='replicate', bias=False)
        s.c1 = nn.Conv2d(i, o, 1, st, bias=False)
        n = 3 if s.id else 2
        s.n = nn.ModuleList([nn.ModuleList([nn.BatchNorm2d(o, affine=False, momentum=.03) for _ in range(2)])
                             for _ in range(n)])
        s.g = nn.ParameterList([nn.Parameter(torch.ones(o)) for _ in range(n)])
        s.b = nn.Parameter(torch.zeros(o))

    def forward(s, x):
        def f(k, y):
            return s.n[k][DOM[0]](y) * s.g[k][None, :, None, None]

        y = f(0, s.c3(x)) + f(1, s.c1(x))
        if s.id:
            y = y + f(2, x)
        return F.relu(y + s.b[None, :, None, None])

    def fold(s):
        """The 3x3 weights without the middle's extras, the middle's extras (o x i), the extra of the branch "as it
        is" (or None) and the bias; with the statistics of game pictures.
        """
        t = [s.g[k].detach().float() / torch.sqrt(s.n[k][1].running_var.float() + 1e-5) for k in range(len(s.n))]
        m = [s.n[k][1].running_mean.float() for k in range(len(s.n))]
        w = s.c3.weight.detach().float() * t[0].view(-1, 1, 1, 1)
        mid = s.c1.weight.detach().float()[:, :, 0, 0] * t[1].view(-1, 1)
        diag = t[2] if s.id else None
        return w, mid, diag, s.b.detach().float() - sum(a * b for a, b in zip(t, m))


class Net2(nn.Module):
    """256x256 in, 128x128 out. deep: how many blocks follow at each size of the way down."""

    def __init__(s, w=(48, 48, 96, 192), deep=(1, 3, 13)):
        super().__init__()
        a, c, d, e = w
        s.w = w
        s.deep = deep

        def many(n, k):
            return nn.Sequential(*[R(n, n) for _ in range(k)])

        s.a = R(5, a, 2)
        s.c1 = R(a, c, 2)
        s.c2 = many(c, deep[0])
        s.d1 = R(c, d, 2)
        s.d2 = many(d, deep[1])
        s.e1 = R(d, e, 2)
        s.e2 = many(e, deep[2])
        s.g = nn.Linear(e * 2, e)
        s.ud = R(e, d)
        s.d3 = R(d, d)
        s.uc = R(d, c)
        s.c3 = R(c, c)
        s.ub = R(c, a)
        s.b3 = R(a, a)
        s.out = nn.Conv2d(a, K + 3, 1)
        s.cls = nn.Linear(e, K)
        s.drop = nn.Dropout(.15)

    def forward(s, x):
        """Returns families, metal, roughness and log variance per spot, and the families of the whole picture."""
        def up(t):
            return F.interpolate(t, scale_factor=2, mode='nearest')

        b = s.a(x)
        c = s.c2(s.c1(b))
        d = s.d2(s.d1(c))
        e = s.e2(s.e1(d))
        g = F.relu(s.g(torch.cat([e.mean((2, 3)), e.amax((2, 3))], 1)))
        e = e + g[:, :, None, None]
        y = s.d3(up(s.ud(e)) + d)
        y = s.c3(up(s.uc(y)) + c)
        y = s.b3(up(s.ub(y)) + b)
        o = s.out(y)
        return o[:, :K], o[:, K], o[:, K + 1], o[:, K + 2], s.cls(s.drop(g))

    def pretrained(s, path):
        """Takes the way down from timm's RepVGG-A0 (.safetensors), or from A1 for its widths."""
        with open(path, 'rb') as fh:
            b = fh.read()
        n = struct.unpack('<Q', b[:8])[0]
        H = json.loads(b[8:8 + n])

        def T(k):
            if H[k]['dtype'] != 'F32':
                return None
            start, end = H[k]['data_offsets']
            return torch.from_numpy(np.frombuffer(b[8 + n + start:8 + n + end], np.float32)
                                    .reshape(H[k]['shape']).copy())

        def put(m, p, first=False):
            for i, q in enumerate(('conv_kxk', 'conv_1x1')):
                W = T(p + '.%s.conv.weight' % q)
                mean = T(p + '.%s.bn.running_mean' % q)
                var = T(p + '.%s.bn.running_var' % q)
                if first:
                    # our colours are (x-.45)*2, theirs (x-mean)/deviation; the other two planes begin at nothing
                    sd = torch.tensor([.229, .224, .225])
                    mu = torch.tensor([.485, .456, .406])
                    mean = mean - (W.sum((2, 3)) * ((.45 - mu) / sd)[None]).sum(1)
                    W = torch.cat([W / (2 * sd).view(1, 3, 1, 1), torch.zeros(W.shape[0], 2, *W.shape[2:])], 1)
                (m.c3 if i == 0 else m.c1).weight.data.copy_(W)
                m.g[i].data.copy_(T(p + '.%s.bn.weight' % q))
                m.b.data.add_(T(p + '.%s.bn.bias' % q))
                for k in m.n[i]:
                    k.running_mean.copy_(mean)
                    k.running_var.copy_(var)
            if m.id:
                m.g[2].data.copy_(T(p + '.identity.weight'))
                m.b.data.add_(T(p + '.identity.bias'))
                for k in m.n[2]:
                    k.running_mean.copy_(T(p + '.identity.running_mean'))
                    k.running_var.copy_(T(p + '.identity.running_var'))

        put(s.a, 'stem', True)
        for st, (first, rest) in enumerate(((s.c1, s.c2), (s.d1, s.d2), (s.e1, s.e2))):
            for j, m in enumerate([first, *rest]):
                put(m, 'stages.%d.%d' % (st, j))
        return s


GROUPS = ('scans', 'props', 'weapons', 'add-ons')


def mean(nets):
    """The mean of networks' weights: of some use only where one went on from the other."""
    return {k: torch.stack([n[k].float() for n in nets]).mean(0).to(v.dtype) for k, v in nets[0].items()}


def main(minutes, out, last_stage, rate, init, soft_path, weights, width, paths, seed, pieces, pieces_soft, together, N=64,
         NO=44, NW=28, NG=168, NP=100):
    """last_stage: blocks of the lowest level. Of a step: N materials with a family, NO atlases of models, NW add-on
    textures, NG game pictures and, where pieces names them, NP pieces of materials the teachers judged. together: all
    of them share the statistics of game pictures, the only ones that ship.
    """
    dev = common.dev
    DT, SC = common.half_precision()
    X, fam, hasM, hold, grp = lessons.materials(paths)
    Y, yf, wt, te, kind, nrev = lessons.games(paths)
    Y = Y.to(dev)
    soft = torch.load(soft_path)
    assert len(soft['P']) == len(Y)
    games = len(Y)
    if pieces:
        more = torch.load(pieces)
        judged = torch.load(pieces_soft)
        assert len(judged['P']) == len(more['Y'])
        n = len(more['Y'])
        soft = {k: torch.cat([soft[k], judged[k]]) for k in 'Pfmrv'}
        Y = torch.cat([Y, more['Y'].to(dev)])
        # their family is known through the teachers alone
        yf = torch.cat([yf, torch.full((n,), -1, device=dev)])
        wt = torch.cat([wt, torch.zeros(n, device=dev)])
        te = torch.cat([te, torch.zeros(n, dtype=torch.bool, device=dev)])
        del more, judged
    else:
        NP = 0
    P = soft['P'].to(dev).float()
    fT, mT, rT, vT = [soft[k].to(dev) for k in 'fmrv']
    del soft
    print('materials', len(X), torch.bincount(grp).tolist(), 'pictures', games, torch.bincount(kind).tolist(),
          'pieces', len(Y) - games, flush=True)

    # The batches of materials are read ahead by three threads, each with its own generator.
    F_, G_, H_ = fam.cpu(), grp.cpu(), hold.cpu()
    ps = torch.nonzero(~H_ & (G_ == 0) & (F_ >= 0))[:, 0]
    cnt = torch.bincount(F_[ps], minlength=K).float().clamp_min(8)
    ws = cnt[F_[ps]]**-.6
    pools = [torch.nonzero(~H_ & (G_ == k))[:, 0] for k in (1, 2, 3)]
    ex = ThreadPoolExecutor(20)
    Q = queue.Queue(6)

    def feed(k):
        r = torch.Generator()
        r.manual_seed(seed * 100 + k)

        def pick(p, n):
            return p[torch.randint(len(p), (n,), generator=r)]

        while True:
            ids = torch.cat([ps[torch.multinomial(ws, N, True, generator=r)],
                             pick(pools[0], NO // 2), pick(pools[1], NO - NO // 2), pick(pools[2], NW)])
            a = np.stack(list(ex.map(lambda i: np.load(X.p[i]), ids.tolist())))
            Q.put((ids, torch.from_numpy(a).pin_memory()))

    for k in range(3):
        threading.Thread(target=feed, args=(k,), daemon=True).start()

    # game pictures: families the teachers name rarely are drawn more often, weapons more often
    gt = torch.nonzero(~te[:games])[:, 0]
    top = P[gt].argmax(1)
    gc = torch.bincount(top, minlength=K).float().clamp_min(20)
    kw = torch.tensor([1., 1., 1.8], device=dev)
    gw = gc[top]**-.4 * kw[kind[gt]]
    torch.manual_seed(seed)
    torch.backends.cudnn.benchmark = True
    net = Net2(width, (1, 3, last_stage)).pretrained(weights).to(dev, memory_format=torch.channels_last)
    if init:
        net.load_state_dict(mean([torch.load(p, map_location=dev)['sd'] for p in init]))
    ema = {k: v.detach().clone() for k, v in net.state_dict().items()}
    # the way down, which knows something already, learns at a lower rate
    back = [p for m in (net.a, net.c1, net.c2, net.d1, net.d2, net.e1, net.e2) for p in m.parameters()]
    known = set(map(id, back))
    new = [p for p in net.parameters() if id(p) not in known]

    def group(params, k):
        return [dict(params=[p for p in params if p.ndim > 1], weight_decay=2e-2, k=k),
                dict(params=[p for p in params if p.ndim <= 1], weight_decay=0, k=k)]

    opt = torch.optim.AdamW(group(back, .3) + group(new, 1.), rate)
    print(sum(p.numel() for p in net.parameters()), 'weights in training',
          round(torch.cuda.memory_allocated() / 2**30, 1), 'GB', flush=True)
    torch.manual_seed(seed)
    g = random.Random(seed)
    t0 = time.time()
    it = 0
    last = t0
    yy, xx = torch.meshgrid(torch.arange(256, device=dev), torch.arange(256, device=dev), indexing='ij')

    def half(t):
        return F.avg_pool2d(t[:, None], 2)[:, 0]

    exams = {n: X(torch.nonzero(H_ & (G_ == k))[:320, 0]) for k, n in enumerate(GROUPS)}
    examM = {n: hasM[torch.nonzero(H_ & (G_ == k))[:320, 0].to(dev)] for k, n in enumerate(GROUPS)}

    def test(sd):
        """Measurements of the weights sd on the held-out pictures and materials, all with the statistics of game
        pictures: export.py keeps no others.
        """
        old = {k: v.clone() for k, v in net.state_dict().items()}
        net.load_state_dict(sd)
        net.eval()
        a = ''

        def small(o):
            """The outputs at the teacher's size, so that the whole set need not stay on the GPU."""
            return (F.avg_pool2d(o[0].float(), 128)[:, :, 0, 0] + o[4].float(),
                    F.avg_pool2d(torch.sigmoid(o[1].float())[:, None], 4)[:, 0],
                    F.avg_pool2d(torch.sigmoid(o[2].float())[:, None], 4)[:, 0])

        with torch.no_grad(), torch.autocast('cuda', dtype=DT):
            DOM[0] = 1
            ti = torch.nonzero(te & (yf >= 0))[:, 0]
            O = [small(net(feat(Y[ti[i:i + 48]].float().permute(0, 3, 1, 2) / 255))) for i in range(0, len(ti), 48)]
            FC, M, R_ = [torch.cat(q) for q in zip(*O)]
            p, k = torch.softmax(FC, 1).max(1)
            ok = k == yf[ti]
            a += 'game right %.3f' % ok.float().mean() + ''.join(
                ' | >%.2f: %.0f%% right %.3f' % (t, 100 * (p > t).float().mean(), ok[p > t].float().mean())
                for t in (.5, .7, .85, .95))
            mt = (k == 0) & (p > .85)
            a += (' | metal claims %d right %.2f' % (int(mt.sum()), float(ok[mt].float().mean()) if mt.any() else 0)
                  + ' | as teacher %.3f' % (k == P[ti].argmax(1)).float().mean())
            b = mT[ti].float() > .6
            q = M > .6
            a += (' | metal px against teacher P %.2f R %.2f'
                  % (float((q & b).sum() / (q.sum() + 1)), float((q & b).sum() / (b.sum() + 1)))
                  + ' | rough against teacher %.3f' % (R_ - rT[ti].float()).abs().mean())
            # The same crops every time; training goes on with its own random numbers afterwards.
            st, on_card = torch.get_rng_state(), torch.cuda.get_rng_state()
            for n, E in exams.items():
                torch.manual_seed(1)
                errors = []
                Z = torch.zeros(3, device=dev)
                for i in range(0, len(E), 32):
                    e = E[i:i + 32]
                    rgb, s, ro, me = crop(e, torch.arange(len(e), device=dev), g)
                    o = net(feat(rgb if n == 'add-ons' else degrade(rgb, s, random.Random(9))))
                    u = half(filled(rgb, ro)) > .9
                    t = half(ro)
                    errors.append(((torch.sigmoid(o[2].float()) - t).abs() * u).sum((1, 2))
                                  / u.sum((1, 2)).clamp_min(1))
                    A = torch.sigmoid(o[1].float()) > .5
                    B = half(me) > .5
                    h = examM[n][i:i + 32].view(-1, 1, 1) & u
                    Z += torch.stack([(A & B & h).sum(), (A & ~B & h).sum(), (~A & B & h).sum()]).float()
                a += ' | %s rough %.3f metal P %.2f R %.2f' % (
                    n, torch.cat(errors).mean(), Z[0] / (Z[0] + Z[1] + 1), Z[0] / (Z[0] + Z[2] + 1))
            torch.set_rng_state(st)
            torch.cuda.set_rng_state(on_card)
        net.load_state_dict(old)
        net.train()
        return a

    def save():
        torch.save(dict(kind=2, w=net.w, deep=net.deep, sd=ema, fam=FAM), out)

    if init:
        print('before', test(ema), flush=True)
    while True:
        q = (time.time() - t0) / 60 / minutes
        if q >= 1:
            break
        for pg in opt.param_groups:
            pg['lr'] = rate * pg['k'] * min(1, it / 300) * (.5 + .5 * math.cos(math.pi * q)) + 2e-6

        ids, raw = Q.get()
        ids = ids.to(dev)
        raw = raw.to(dev, non_blocking=True)
        rgb, s, ro, me = crop(raw, torch.arange(len(raw), device=dev), g)
        V = filled(rgb, ro)
        V[:N] = 1
        hm = hasM[ids].float().view(-1, 1, 1).expand(-1, 256, 256).clone()
        FA = fam[ids].view(-1, 1, 1).expand(-1, 256, 256).clone()
        # the first half of the materials with a family becomes sheets of several pieces
        m = rects(N // 2, g, g.randint(2, 4))
        src = torch.arange(N, device=dev).view(-1, 1, 1).expand(-1, 256, 256).clone()
        src[:N // 2] = (src[:N // 2] + m * g.randint(1, 6)) % N

        def pick(t):
            return torch.cat([t[:N][src, yy, xx], t[N:]])

        rgb = torch.stack([pick(rgb[:, c]) for c in range(3)], 1)
        s = torch.stack([pick(s[:, c]) for c in range(2)], 1)
        ro, me, hm, FA = pick(ro), pick(me), pick(hm), pick(FA)
        # materials and atlases are made to look like game textures; add-on textures are such already
        L = N + NO
        x1 = degrade(rgb[:L], s[:L], g)
        w = tone(rgb[L:], .85, 1.2, .94, 1.06)

        # game pictures: cut and mirrored, the teachers' planes with them
        gi = gt[torch.multinomial(gw, NG, True)]
        if NP:
            gi = torch.cat([gi, torch.randint(games, len(Y), (NP,), device=dev)])[torch.randperm(NG + NP, device=dev)]
        n = len(gi)
        y = Y[gi].float().permute(0, 3, 1, 2) / 255
        sc = torch.empty(n, device=dev).uniform_(.5, 1)
        sc = torch.where(torch.rand(n, device=dev) < .35, torch.ones_like(sc), sc)
        fl = torch.randint(0, 2, (n,), device=dev) * 2 - 1.
        tx, ty = [(1 - sc) * torch.empty(n, device=dev).uniform_(-1, 1) for _ in range(2)]
        A = torch.stack([torch.stack([sc * fl, 0 * sc, tx], 1), torch.stack([0 * sc, sc, ty], 1)], 1)
        grid = F.affine_grid(A, (n, 3, 256, 256), align_corners=False)
        y = F.grid_sample(y, grid, mode='bilinear', padding_mode='border', align_corners=False)
        G3 = F.affine_grid(A, (n, 1, 32, 32), align_corners=False)

        def at(t):
            planes = t[gi].float() if t.ndim == 4 else t[gi][:, None].float()
            return F.grid_sample(planes, G3, mode='bilinear', padding_mode='border', align_corners=False)

        tf = torch.softmax(at(fT), 1)
        tm, trg, tv = at(mT)[:, 0], at(rT)[:, 0], at(vT)[:, 0]
        TP = P[gi]
        yl = yf[gi]
        k = (yl >= 0).float() * wt[gi]
        y = tone(y)

        # half of the pictures get a piece of another, and so do their lessons
        h = n // 2
        w_, h_ = g.randint(8, 26), g.randint(8, 26)
        x0, y0 = g.randint(0, 32 - w_), g.randint(0, 32 - h_)
        j = torch.randperm(h, device=dev)
        a = w_ * h_ / 1024.

        def patch(t, z):
            """t with a rectangle of another picture; z: how many of its pixels one of the 32x32 spots has."""
            u = t[:h].clone()
            rows, columns = slice(y0 * z, (y0 + h_) * z), slice(x0 * z, (x0 + w_) * z)
            u[..., rows, columns] = t[:h][j][..., rows, columns]
            return torch.cat([u, t[h:]])

        y = patch(y, 8)
        tf = patch(tf, 1)
        tm = patch(tm, 1)
        trg = patch(trg, 1)
        tv = patch(tv, 1)
        TP = torch.cat([TP[:h] * (1 - a) + TP[:h][j] * a, TP[h:]])
        # a patched picture has no reviewed family; the others count twice
        k = torch.cat([k[:h] * 0, k[h:] * 2])

        with torch.autocast('cuda', dtype=DT):
            if together:
                DOM[0] = 1
                o = net(feat(torch.cat([x1, w, y])).contiguous(memory_format=torch.channels_last))
                o1, o2 = [t[:L] for t in o], [t[L:] for t in o]
            else:
                DOM[0] = 0
                o1 = net(feat(x1).contiguous(memory_format=torch.channels_last))
                DOM[0] = 1
                o2 = net(feat(torch.cat([w, y])).contiguous(memory_format=torch.channels_last))

        # the materials' loss; the add-on textures went through with the game's statistics
        f_ = o1[0].float()
        m_ = torch.cat([o1[1], o2[1][:NW]]).float()
        r_ = torch.cat([o1[2], o2[2][:NW]]).float()
        v = torch.cat([o1[3], o2[3][:NW]]).float().clamp(-7, 1)
        u = half(V)
        W = torch.cat([torch.ones(L), torch.ones(NW) * 1.6]).to(dev).view(-1, 1, 1)
        hh = half(hm) * u * W
        e = torch.sigmoid(r_) - half(ro)
        metal = F.binary_cross_entropy_with_logits(m_, half(me), reduction='none',
                                                   pos_weight=torch.tensor(1.3, device=dev))
        l = (F.cross_entropy(f_[:N], FA[:N, ::2, ::2], ignore_index=-1, label_smoothing=.05) * .35
             + (metal * hh).sum() / hh.sum() * 1.1
             + (((e * e * torch.exp(-v) + v) * torch.exp(v.detach() * .5)) * u * W).mean() * .5
             + (e.abs() * u * W).mean() * 1.1)

        # the game pictures' loss: the teachers' judgement, and the reviewed family where there is one
        f_, m_, r_, v_, c_ = [t[NW:].float() for t in o2]

        def q4(t):
            return F.avg_pool2d(t[:, None] if t.ndim == 3 else t, 4)

        lp = F.log_softmax(c_ + f_.mean((2, 3)), 1)
        l = l - (TP * lp).sum(1).mean() * 1.4 - (tf * F.log_softmax(q4(f_), 1)).sum(1).mean() * .6
        metal = F.binary_cross_entropy_with_logits(q4(m_)[:, 0], tm, pos_weight=torch.tensor(1.2, device=dev))
        rough = ((torch.sigmoid(q4(r_)[:, 0]) - trg).abs() * torch.exp(-tv.clamp(-6, 0) * .25)).mean()
        l = (l
             + metal * 1.0
             + rough * .7
             + (q4(v_)[:, 0] - tv).abs().mean() * .1
             + (F.nll_loss(lp, yl.clamp_min(0), reduction='none') * k).mean() * .3)

        opt.zero_grad(set_to_none=True)
        SC.scale(l).backward()
        SC.unscale_(opt)
        nn.utils.clip_grad_norm_(net.parameters(), 2.)
        SC.step(opt)
        SC.update()
        with torch.no_grad():
            d = min(.9995, (1 + it) / (10 + it))
            for kk, vv in net.state_dict().items():
                if vv.is_floating_point():
                    ema[kk].lerp_(vv, 1 - d)
                else:
                    ema[kk].copy_(vv)
        it += 1
        if time.time() - last > (60 if it < 700 else 300):
            last = time.time()
            print(it, '%.0f s' % (last - t0), 'loss %.3f' % float(l.detach()), 'waiting' if Q.qsize() == 0 else '',
                  test(ema), flush=True)
            save()

    print('END', it, test(ema), flush=True)
    save()
    print('SAVED', flush=True)
    # without waiting for the reading threads
    os._exit(0)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='Train the small network.')
    parser.add_argument('minutes', type=float)
    parser.add_argument('out', help='the network, .pt')
    parser.add_argument('blocks', type=int, help='blocks of the lowest level')
    parser.add_argument('rate', type=float, help='the highest learning rate')
    parser.add_argument('init', nargs='*', help='a network to go on from, .pt; of several the mean of their weights')
    lessons.add_paths(parser)
    parser.add_argument('--soft', default='/content/soft.pt', help="the teachers' judgement")
    parser.add_argument('--pieces', help='pieces of the materials, as pieces.py cut them')
    parser.add_argument('--pieces-soft', help="the teachers' judgement of them")
    parser.add_argument('--together', action='store_true', help='the materials learn with the statistics that ship')
    parser.add_argument('--weights', default='/content/pre/a0.safetensors', help="timm's RepVGG-A0, or A1")
    parser.add_argument('--width', type=int, nargs=4, default=(48, 48, 96, 192),
                        help='channels at the four sizes; 64 64 128 256 for A1')
    parser.add_argument('--seed', type=int, default=6)
    args = parser.parse_args()
    main(args.minutes, args.out, args.blocks, args.rate, args.init, args.soft, args.weights, tuple(args.width), args,
         args.seed, args.pieces, args.pieces_soft, args.together)
