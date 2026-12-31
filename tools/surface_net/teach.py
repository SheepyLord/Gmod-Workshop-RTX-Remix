"""Teaches a strong teacher for the small network of the surface converter further.

The teacher is DINOv2 (ViT-L/14, Apache-2.0, Meta; from torch.hub) with small heads. It sees the texture at 448x448
and says family, metal and roughness. This goes on from a saved teacher: its last blocks and the heads learn from the
materials of lessons.py (measured) and from the game pictures with a family. Then it judges every game picture, as it
is and mirrored.
"""
import argparse
import random
import time

import numpy as np
import torch
import torch.nn as nn
import torch.nn.functional as F

import common
import lessons
from common import K, crop, degrade, filled, rects, tone


class Teacher(nn.Module):

    def __init__(s, name):
        super().__init__()
        s.name = name
        s.v = torch.hub.load('facebookresearch/dinov2', name)
        d = s.v.embed_dim
        s.q = nn.Sequential(nn.LayerNorm(d * 2), nn.Linear(d * 2, 512), nn.GELU(), nn.Linear(512, K + 3))
        s.c = nn.Sequential(nn.LayerNorm(d * 2), nn.Dropout(.2), nn.Linear(d * 2, K))
        s.register_buffer('mu', torch.tensor([.485, .456, .406])[None, :, None, None])
        s.register_buffer('sd', torch.tensor([.229, .224, .225])[None, :, None, None])

    def forward(s, x):
        """Returns families, metal, roughness and log variance at 32x32, and the families of the whole picture."""
        x = F.interpolate(x, size=(448, 448), mode='bicubic', align_corners=False).clamp(0, 1)
        o = s.v.forward_features((x - s.mu) / s.sd)
        t = o['x_norm_patchtokens']
        g = o['x_norm_clstoken']
        n = len(x)
        both = torch.cat([t, g[:, None].expand(-1, t.shape[1], -1)], 2)
        p = s.q(both).transpose(1, 2).reshape(n, K + 3, 32, 32)
        return p[:, :K], p[:, K], p[:, K + 1], p[:, K + 2], s.c(torch.cat([g, t.mean(1)], 1))


def load(path):
    """A teacher this script saved, ready to go on or to judge."""
    ck = torch.load(path, map_location='cpu')
    net = Teacher(ck['name'])
    net.load_state_dict({k: v.float() if v.is_floating_point() else v for k, v in ck['sd'].items()})
    return net.to(common.dev)


def judge(net, Y):
    """What net says of the pictures Y (uint8, n x 256 x 256 x 3): the five answers of its forward."""
    DT, _ = common.half_precision()
    r = []
    with torch.no_grad(), torch.autocast('cuda', dtype=DT):
        for b in Y.split(64):
            r.append([t.float() for t in net(b.to(common.dev).float().permute(0, 3, 1, 2) / 255)])
    return [torch.cat(t) for t in zip(*r)]


def judgement(net, Y, mirrored):
    """What the student learns of the pictures Y: families of the whole (P) and of every spot (f), metal, roughness
    and its uncertainty (m, r, v). mirrored: what net says of the mirrored picture counts as much.
    """
    net.eval()

    def both(a, b):
        """The mean of two answers given as logits."""
        return torch.logit(((torch.sigmoid(a) + torch.sigmoid(b)) / 2).clamp(1e-4, 1 - 1e-4))

    out = []
    for part in Y.split(4096):
        f, m, r, v, c = judge(net, part)
        P = torch.softmax(c + f.mean((2, 3)), 1)
        f = torch.log_softmax(f, 1)
        if mirrored:
            f2, m2, r2, v2, c2 = [t.flip(-1) if t.ndim > 2 else t for t in judge(net, part.flip(2))]
            P = (P + torch.softmax(c2 + f2.mean((2, 3)), 1)) / 2
            f = torch.logsumexp(torch.stack([f, torch.log_softmax(f2, 1)]), 0)
            m, r, v = both(m, m2), both(r, r2), torch.maximum(v, v2)
        out.append([t.half().cpu() for t in (P, f, torch.sigmoid(m), torch.sigmoid(r), v)])
    return dict(zip('Pfmrv', [torch.cat(t) for t in zip(*out)]))


def draw(X, pool, weights, n, g):
    """n materials of a pool: their numbers, pictures, slopes, roughness and metal."""
    ids = pool[torch.multinomial(weights, n, True)]
    rgb, s, ro, me = crop(X, ids, g)
    return ids, rgb, s, ro, me


class Call:
    """Lets crop() index the materials, which are read when called."""

    def __init__(s, X):
        s.X = X

    def __getitem__(s, ids):
        return s.X(ids.cpu())


def main(minutes, src, out, soft_path, paths, tuned, N, NO, NW, NG, seed):
    """Of a step: N materials with a family, NO atlases of models, NW add-on textures, NG game pictures. The last
    `tuned` blocks of the model learn too.
    """
    dev = common.dev
    DT, SC = common.half_precision()
    X, fam, hasM, hold, grp = lessons.materials(paths)
    Y, yf, wt, te, kind, nrev = lessons.games(paths)
    Q = Call(X)
    print('materials', len(X), torch.bincount(grp).tolist(), 'pictures', len(Y), torch.bincount(kind).tolist(),
          'with a family', int((yf >= 0).sum()), flush=True)
    net = load(src)
    blocks = len(net.v.blocks)
    for p in net.v.parameters():
        p.requires_grad = False
    slow = [p for b in net.v.blocks[blocks - tuned:] for p in b.parameters()] + list(net.v.norm.parameters())
    for p in slow:
        p.requires_grad = True
    opt = torch.optim.AdamW([dict(params=slow, lr=0, base=2e-5),
                             dict(params=[*net.q.parameters(), *net.c.parameters()], lr=0, base=4e-4)],
                            weight_decay=.05)

    def pool(group):
        return torch.nonzero(~hold & (grp == group))[:, 0]

    def even(ids):
        return torch.ones(len(ids), device=dev)

    # materials with a family: rare families are drawn more often
    ps = torch.nonzero(~hold & (grp == 0) & (fam >= 0))[:, 0]
    cnt = torch.bincount(fam[ps], minlength=K).float().clamp_min(8)
    ws = cnt[fam[ps]]**-.6
    props = pool(1)
    weapons = pool(2)
    addons = pool(3)
    # game pictures: rare families more often, weapons twice
    gt = torch.nonzero(~te & (yf >= 0))[:, 0]
    gc = torch.bincount(yf[gt], minlength=K).float().clamp_min(8)
    kc = torch.tensor([1., 1., 2.], device=dev)
    gw = gc[yf[gt]]**-.5 * wt[gt] * kc[kind[gt]]
    torch.manual_seed(seed)
    g = random.Random(seed)
    t0 = time.time()
    it = 0
    last = t0

    def test():
        """One line of measurements on the held-out game pictures and materials."""
        net.eval()
        ti = torch.nonzero(te & (yf >= 0))[:, 0]
        f_, m_, r_, v_, c_ = judge(net, Y[ti.cpu()])
        P = torch.softmax(c_ + f_.mean((2, 3)), 1)
        p, k = P.max(1)
        ok = k == yf[ti]
        a = 'game right %.3f' % ok.float().mean() + ''.join(
            ' | >%.2f: %.0f%% right %.3f' % (t, 100 * (p > t).float().mean(), ok[p > t].float().mean())
            for t in (.5, .7, .85, .95))
        mt = (k == 0) & (p > .85)
        a += ' | metal claims %d right %.2f' % (int(mt.sum()), float(ok[mt].float().mean()) if mt.any() else 0)
        # The same crops every time; training goes on with its own random numbers afterwards.
        st, on_card = torch.get_rng_state(), torch.cuda.get_rng_state()
        for name, group in (('scans', 0), ('props', 1), ('weapons', 2), ('add-ons', 3)):
            torch.manual_seed(1)
            hi = torch.nonzero(hold & (grp == group))[:320, 0]
            E = []
            B = []
            Z = torch.zeros(3, device=dev)
            with torch.no_grad(), torch.autocast('cuda', dtype=DT):
                for i in range(0, len(hi), 16):
                    j = hi[i:i + 16]
                    rgb, s, ro, me = crop(Q, j, g)
                    # the add-ons' textures are game pictures already
                    x = rgb if name == 'add-ons' else degrade(rgb, s, random.Random(9))
                    f2, m2, r2, v2, c2 = net(x)
                    t = F.avg_pool2d(ro[:, None], 8)[:, 0]
                    u = F.avg_pool2d(filled(rgb, ro)[:, None], 8)[:, 0] > .9
                    un = u.sum((1, 2)).clamp_min(1)
                    E.append(((torch.sigmoid(r2.float()) - t).abs() * u).sum((1, 2)) / un)
                    own = ((t * u).sum((1, 2)) / un).view(-1, 1, 1)
                    B.append(((t - own).abs() * u).sum((1, 2)) / un)
                    b = F.avg_pool2d(me[:, None], 8)[:, 0] > .5
                    A = torch.sigmoid(m2.float()) > .5
                    h = hasM[j].view(-1, 1, 1) & u
                    Z += torch.stack([(A & b & h).sum(), (A & ~b & h).sum(), (~A & b & h).sum()]).float()
            a += ' | %s rough %.3f (own mean %.3f) metal P %.2f R %.2f' % (
                name, torch.cat(E).mean(), torch.cat(B).mean(), Z[0] / (Z[0] + Z[1] + 1), Z[0] / (Z[0] + Z[2] + 1))
        torch.set_rng_state(st)
        torch.cuda.set_rng_state(on_card)
        net.train()
        return a

    print('before', test(), flush=True)
    net.train()

    def pool8(t):
        return F.avg_pool2d(t[:, None].float(), 8)[:, 0]

    def near(t):
        return t[:, 4::8, 4::8]

    yy, xx = torch.meshgrid(torch.arange(256, device=dev), torch.arange(256, device=dev), indexing='ij')
    while True:
        q = (time.time() - t0) / 60 / minutes
        if q >= 1:
            break
        for pg in opt.param_groups:
            pg['lr'] = pg['base'] * min(1, it / 150) * (.5 + .5 * np.cos(np.pi * q)) + 1e-7
        ids, rgb, s, ro, me = draw(Q, ps, ws, N, g)
        fa = fam[ids]
        hm = hasM[ids]
        if g.random() < .5:  # sheets of two or three substances
            m = rects(N, g, g.randint(2, 3))
            src_ = (torch.arange(N, device=dev).view(-1, 1, 1) + m * g.randint(1, 4)) % N
            rgb = torch.stack([rgb[:, c][src_, yy, xx] for c in range(3)], 1)
            s = torch.stack([s[:, c][src_, yy, xx] for c in range(2)], 1)
            ro, me = ro[src_, yy, xx], me[src_, yy, xx]
            FA = fa[src_]
            HM = hm[src_]
            mixed = True
        else:
            FA = fa.view(-1, 1, 1).expand(-1, 256, 256)
            HM = hm.view(-1, 1, 1).expand(-1, 256, 256)
            mixed = False
        h = NO // 2
        ia, ra, sa, roa, mea = draw(Q, props, even(props), NO - h, g)
        ib, rb, sb, rob, meb = draw(Q, weapons, even(weapons), h, g)
        iw, rw, sw, row, mew = draw(Q, addons, even(addons), NW, g)
        x1 = degrade(torch.cat([rgb, ra, rb]), torch.cat([s, sa, sb]), g)
        RO = pool8(torch.cat([ro, roa, rob, row]))
        ME = pool8(torch.cat([me, mea, meb, mew]))
        # V: where a material holds something. H: and its metal is known.
        V = torch.cat([torch.ones(N, 32, 32, device=dev),
                       pool8(filled(torch.cat([ra, rb, rw]), torch.cat([roa, rob, row])))])
        H = torch.cat([near(HM).float(),
                       hasM[torch.cat([ia, ib, iw])].float().view(-1, 1, 1).expand(-1, 32, 32)]) * V
        nm_ = N + NO + NW
        gi = gt[torch.multinomial(gw, NG, True)]
        y = Y[gi.cpu()].to(dev).float().permute(0, 3, 1, 2) / 255
        y = y.flip(3) if g.random() < .5 else y
        if g.random() < .6:
            a = g.randint(140, 256)
            t, l = g.randint(0, 256 - a), g.randint(0, 256 - a)
            y = y[:, :, t:t + a, l:l + a]
        y = tone(F.interpolate(y, size=(256, 256), mode='bilinear', align_corners=False))

        with torch.autocast('cuda', dtype=DT):
            o = net(torch.cat([x1, tone(rw, .85, 1.2, .94, 1.06), y]))
        f_, m_, r_, v_, c_ = [t.float() for t in o]
        # of the batch: N materials with a family, NO atlases, NW add-on textures, then the game pictures
        W = torch.cat([torch.ones(N), torch.ones(NO), torch.ones(NW) * 1.5]).to(dev).view(-1, 1, 1)
        metal = F.binary_cross_entropy_with_logits(m_[:nm_], ME, reduction='none')
        l = (F.cross_entropy(f_[:N], near(FA), ignore_index=-1, label_smoothing=.05) * .6
             + ((metal * H * W).sum() / (H * W).sum()) * 1.1)
        if not mixed:
            l = l + F.cross_entropy(c_[:N], fa, label_smoothing=.05) * .25
        e = torch.sigmoid(r_[:nm_]) - RO
        v = v_[:nm_].clamp(-7, 1)
        l = (l
             + (((e * e * torch.exp(-v) + v) * torch.exp(v.detach() * .5)) * W * V).mean() * .6
             + (e.abs() * W * V).mean())
        yl = yf[gi]
        nm = ((yl != 0) & (yl != 1) & (kind[gi] == 0)).float()
        im = (yl == 0).float()
        family = F.cross_entropy(c_[nm_:] + f_[nm_:].mean((2, 3)), yl, reduction='none', label_smoothing=.08)
        l = (l
             + (family * wt[gi]).mean()
             + (F.softplus(m_[nm_:]).mean((1, 2)) * nm * wt[gi]).mean() * .6
             + (F.softplus(-m_[nm_:].mean((1, 2))) * im * wt[gi]).mean() * .3)
        opt.zero_grad(set_to_none=True)
        SC.scale(l).backward()
        SC.unscale_(opt)
        nn.utils.clip_grad_norm_([p for p in net.parameters() if p.requires_grad], 1.)
        SC.step(opt)
        SC.update()
        it += 1
        if time.time() - last > 240:
            last = time.time()
            print(it, '%.0f s' % (last - t0), 'loss %.3f' % float(l.detach()), test(), flush=True)

    print('END', it, test(), flush=True)
    # what it says of the mirrored picture counts as much
    soft = judgement(net, Y, mirrored=True)
    torch.save(dict(soft, y=yf.cpu(), w=wt.cpu(), te=te.cpu(), kind=kind.cpu(), nrev=nrev), soft_path)
    half = {k: v.half() if v.is_floating_point() else v for k, v in net.state_dict().items()}
    torch.save(dict(name=net.name, sd=half), out)
    print('SAVED', flush=True)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description='Teach a teacher further and let it judge the game pictures.')
    parser.add_argument('minutes', type=float)
    parser.add_argument('start', help='the teacher to go on from, .pt')
    parser.add_argument('out', help='the teacher, .pt')
    lessons.add_paths(parser)
    parser.add_argument('--soft', default='/content/soft.pt', help="the teacher's judgement, written")
    parser.add_argument('--blocks', type=int, default=8, help='how many of the last blocks learn')
    parser.add_argument('--batch-scans', type=int, default=16, help='materials with a family a step')
    parser.add_argument('--batch-objects', type=int, default=14, help='atlases of models a step')
    parser.add_argument('--batch-addons', type=int, default=10, help="add-ons' own textures a step")
    parser.add_argument('--batch-pictures', type=int, default=44, help='game pictures a step')
    parser.add_argument('--seed', type=int, default=5)
    args = parser.parse_args()
    main(args.minutes, args.start, args.out, args.soft, args, args.blocks, args.batch_scans, args.batch_objects,
         args.batch_addons, args.batch_pictures, args.seed)
