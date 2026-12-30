"""Turns a trained network into the package's rtx_surface_net.dat (layouts in surface_net.cpp).

The normalisation is folded into the weights, which are 8 bits with a scale and a bias for every output; the file
also holds what its own network answers for the golden picture. A checkpoint of student.py gives layout 2, where every
convolution is kept in three parts; one of the first network gives layout 1.
"""
import argparse
import struct
import zlib

import numpy as np
import torch
import torch.nn.functional as F

from common import DOM, K, feat
from student import Net2

MARK = 0x4E534C4E


def golden():
    """The picture both this file and the converter answer, to see that they compute the same."""
    x, y = np.meshgrid(np.arange(256), np.arange(256))
    picture = np.stack([(x * 7) % 256, (y * 5) % 256, (x + y) % 256])[None]
    return torch.from_numpy(picture.astype(np.float32) / 255)


def save(dst, body):
    """The file: the body and its CRC."""
    with open(dst, 'wb') as f:
        f.write(body + struct.pack('<I', zlib.crc32(body)))


def layout1(ck, dst):
    """The first network: plain convolutions."""
    sd = ck['sd']
    w = ck['w']
    deep = ck['deep']
    T = {}

    def seq(n, k):
        return ['%s.%d' % (n, i) for i in range(k)]

    D = dict(b2=seq('b2', deep[0]), c2=seq('c2', deep[1]), d2=seq('d2', deep[2]), e2=seq('e2', deep[3]))
    down = ['a', 'b1', *D['b2'], 'c1', *D['c2'], 'd1', *D['d2'], 'e1', *D['e2']]
    back = 'ud d3 uc c3 ub b3'.split()

    def conv(n):
        W = sd[n + '.c.weight'].float()
        var = sd[n + '.n.1.running_var'].float()  # n.1: the game textures' statistics
        mean = sd[n + '.n.1.running_mean'].float()
        k = sd[n + '.g'].float() / torch.sqrt(var + 1e-5)
        return W * k.view(-1, 1, 1, 1), sd[n + '.b'].float() - mean * k

    for n in down + back:
        T[n] = conv(n)
    for n in 'g out cls'.split():
        T[n] = (sd[n + '.weight'].float(), sd[n + '.bias'].float())
    raw = bytearray()
    for n in down + ['g'] + back + ['out', 'cls']:
        W, b = T[n]
        m = W.reshape(W.shape[0], -1).numpy()
        s = np.maximum(np.abs(m).max(1) / 127, 1e-12).astype(np.float32)
        q = np.clip(np.round(m / s[:, None]), -127, 127).astype(np.int8)
        for i in range(len(s)):
            raw += struct.pack('<ff', s[i], float(b[i]))
        raw += q.tobytes()
        # from here on the network runs with the rounded weights, as the game will
        T[n] = (torch.from_numpy(q.astype(np.float32) * s[:, None]).reshape(W.shape), b)

    def run(rgb):
        l = (rgb * torch.tensor([.299, .587, .114])[None, :, None, None]).sum(1, keepdim=True)
        m = l.mean((2, 3), keepdim=True)
        d = l.std((2, 3), keepdim=True).clamp_min(.04)
        spread = rgb.amax(1, keepdim=True) - rgb.amin(1, keepdim=True)
        x = torch.cat([(rgb - .45) * 2, (l - m) / d * .5, spread * 3 - .5], 1)

        def C(n, x, st=1):
            W, b = T[n]
            y = F.relu(F.conv2d(F.pad(x, (1, 1, 1, 1), mode='replicate'), W, b, stride=st))
            return y + x if st == 1 and W.shape[0] == W.shape[1] else y

        def up(t):
            return F.interpolate(t, scale_factor=2, mode='nearest')

        def L(k, t):
            for n in D[k]:
                t = C(n, t)
            return t

        b = L('b2', C('b1', C('a', x, 2)))
        c = L('c2', C('c1', b, 2))
        d = L('d2', C('d1', c, 2))
        e = L('e2', C('e1', d, 2))
        g = F.relu(F.linear(torch.cat([e.mean((2, 3)), e.amax((2, 3))], 1), *T['g']))
        e = e + g[:, :, None, None]
        y = C('d3', up(C('ud', e)) + d)
        y = C('c3', up(C('uc', y)) + c)
        y = C('b3', up(C('ub', y)) + b)
        return F.conv2d(y, *T['out']), F.linear(g, *T['cls'])

    with torch.no_grad():
        _, whole = run(golden())
    body = struct.pack('<II9H18f', MARK, 1, *w, *deep, *whole[0].tolist()) + bytes(raw)
    save(dst, body)
    print(dst, len(body) + 4, 'bytes, widths', w, deep)
    return run


def bits(t):
    """8 bits with a scale for every output: the whole numbers, the scales and what they stand for."""
    m = t.reshape(len(t), -1)
    s = (m.abs().max(1).values / 127).clamp_min(1e-12)
    q = torch.round(m / s[:, None]).clamp(-127, 127)
    return q.to(torch.int8).numpy(), s, (q * s[:, None]).reshape(t.shape)


def layout2(ck, dst):
    """student.py's network: of every layer the 3x3 weights, the middle's extras and the identity's."""
    n = Net2(ck['w'], ck['deep'])
    n.load_state_dict({k: v.float() if v.is_floating_point() else v for k, v in ck['sd'].items()})
    n = n.cpu().eval()
    raw = bytearray()
    W = {}

    def conv(name, m):
        w, mid, diag, b = m.fold()
        q, s, r = bits(w)
        qm, sm, rm = bits(mid)
        diag = torch.zeros(len(w)) if diag is None else diag
        for i in range(len(w)):
            raw.extend(struct.pack('<4f', float(s[i]), float(b[i]), float(sm[i]), float(diag[i])))
        raw.extend(q.tobytes())
        raw.extend(qm.tobytes())
        # one 3x3 kernel out of the three parts, as the game will add them
        r = r.clone()
        r[:, :, 1, 1] += rm
        if m.id:
            r[:, :, 1, 1] += torch.diag(diag)
        W[name] = (r, b, m.st)

    def line(name, m):
        q, s, r = bits(m.weight.detach().float())
        b = m.bias.detach().float()
        for i in range(len(s)):
            raw.extend(struct.pack('<ff', float(s[i]), float(b[i])))
        raw.extend(q.tobytes())
        W[name] = (r, b)

    def seq(k, m):
        return [('%s.%d' % (k, i), x) for i, x in enumerate(m)]

    for k, m in [('a', n.a), ('c1', n.c1), *seq('c2', n.c2), ('d1', n.d1), *seq('d2', n.d2), ('e1', n.e1),
                 *seq('e2', n.e2)]:
        conv(k, m)
    line('g', n.g)
    for k in 'ud d3 uc c3 ub b3'.split():
        conv(k, getattr(n, k))
    line('out', n.out)
    line('cls', n.cls)

    def run(rgb, dv='cpu'):
        x = feat(rgb)

        def C(k, x):
            return F.relu(F.conv2d(F.pad(x, (1, 1, 1, 1), mode='replicate'), W[k][0].to(dv), W[k][1].to(dv),
                                   stride=W[k][2]))

        def up(t):
            return F.interpolate(t, scale_factor=2, mode='nearest')

        def T(k):
            return tuple(t.to(dv) for t in W[k])

        def deep(k, x):
            for i in range(len(getattr(n, k))):
                x = C('%s.%d' % (k, i), x)
            return x

        b = C('a', x)
        c = deep('c2', C('c1', b))
        d = deep('d2', C('d1', c))
        e = deep('e2', C('e1', d))
        g = F.relu(F.linear(torch.cat([e.mean((2, 3)), e.amax((2, 3))], 1), *T('g')))
        e = e + g[:, :, None, None]
        y = C('d3', up(C('ud', e)) + d)
        y = C('c3', up(C('uc', y)) + c)
        y = C('b3', up(C('ub', y)) + b)
        return F.conv2d(y, *T('out')), F.linear(g, *T('cls'))

    gold = golden()
    with torch.no_grad():
        planes, whole = run(gold)
        DOM[0] = 1
        o = n(feat(gold))
        a, c, d, e = ck['w']
        print('8 bits against the trained: whole %.4f, spots %.4f'
              % ((whole - o[4]).abs().max(), (planes[:, :K] - o[0]).abs().mean()))
    body = (struct.pack('<II9H18f', MARK, 2, a, a, c, d, e, 0, *ck['deep'], *whole[0].tolist())
            + bytes(raw))
    save(dst, body)
    print(dst, len(body) + 4, 'bytes', ck['w'], ck['deep'])
    return run


def main(src, dst):
    """Writes dst from the checkpoint src; returns the exported network as a function of pictures."""
    ck = torch.load(src, map_location='cpu', weights_only=False)
    return (layout2 if ck.get('kind') == 2 else layout1)(ck, dst)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description="Write the package's network file.")
    parser.add_argument('src', help='the trained network, .pt')
    parser.add_argument('dst', help='rtx_surface_net.dat')
    args = parser.parse_args()
    main(args.src, args.dst)
