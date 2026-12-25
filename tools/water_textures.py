"""Makes the pictures of RTX Water's white water: spray, air bubbles, mist and wet marks, with the tag textures that carry them into
the renderer. Everything is drawn here from formulas, nothing is taken from anywhere. See water_textures.py.md."""
import argparse
import io
import json
import struct
import sys
import zlib
from pathlib import Path

import numpy as np
import xxhash
from PIL import Image
from scipy import ndimage as ndi
from scipy.interpolate import PchipInterpolator

REFERENCE = 110 / 255          # the materials' alpha test: covered from here on


# ------------------------------------------------------------------------------------------------ drawing

def noise(rng, size, freq, octaves=4, gain=.5):
    """Smooth random hills that repeat at the edges, 0 to 1."""
    out, amp, total = np.zeros((size, size), np.float32), 1., 0.
    for o in range(octaves):
        f = int(freq * 2 ** o)
        g = rng.random((f, f)).astype(np.float32)
        x = np.arange(size) / size * f
        i = np.floor(x).astype(int)
        t = x - i
        t = t * t * t * (t * (t * 6 - 15) + 10)
        a, b = i % f, (i + 1) % f
        u, v = t[None, :], t[:, None]
        out += amp * ((g[a][:, a] * (1 - u) + g[a][:, b] * u) * (1 - v) + (g[b][:, a] * (1 - u) + g[b][:, b] * u) * v)
        total += amp
        amp *= gain
    return out / total


def smooth(x, a, b):
    t = np.clip((x - a) / (b - a), 0, 1)
    return t * t * (3 - 2 * t)


def grid(size):
    y, x = (np.mgrid[0:size, 0:size].astype(np.float32) + .5) / size * 2 - 1
    return x, y


def window(size, x, y, reach, margin=1):
    """The pixels within `reach` of (x, y), or None where that leaves the picture."""
    px = 2 / size
    i0, i1 = int((y - reach + 1) / px) - 1, int((y + reach + 1) / px) + 2
    j0, j1 = int((x - reach + 1) / px) - 1, int((x + reach + 1) / px) + 2
    return (slice(i0, i1), slice(j0, j1)) if i0 >= margin and j0 >= margin and i1 < size - margin and j1 < size - margin else None


def octahedral(n):
    """Normals as the renderer's AperturePBR materials store them (encoding 0): two numbers, 0 to 1."""
    n = n / np.linalg.norm(n, axis=-1, keepdims=True)
    p = n[..., :2] / (np.abs(n[..., 0]) + np.abs(n[..., 1]) + n[..., 2])[..., None]
    return np.stack([p[..., 0] + p[..., 1], p[..., 0] - p[..., 1]], -1) * .5 + .5


class Net:
    """A thin sheet of water tearing: holes open and grow at a steady speed (Taylor and Culick), what is left between them are strings,
    which neck and break into beads (Plateau and Rayleigh). field(t): distance to the edge of the water, positive inside, t 0 to 1."""

    def __init__(self, seed, size):
        r = np.random.default_rng(seed)
        self.x0, self.y0 = x, y = grid(size)
        w1, w2, w3, w4 = (noise(r, size, f, 3) - .5 for f in (3, 3, 9, 9))
        self.x, self.y = x + .26 * w1 + .06 * w3, (y + .30 * w2 + .06 * w4) * .46       # drawn out along the way it flies
        holes = []
        for _ in range(9000):
            p = r.uniform(-1.15, 1.15, 2) * [1, .55]
            if all((p[0] - q[0]) ** 2 + (p[1] - q[1]) ** 2 > .088 ** 2 for q in holes):
                holes.append(p)
            if len(holes) >= 230:
                break
        self.holes = np.array(holes, np.float32)
        n, far = len(holes), np.hypot(self.holes[:, 0], self.holes[:, 1] * 2)
        self.born = np.clip(.62 * r.random(n) ** .7 - .22 * far + .10, 0, 1.2)          # the edge tears first
        self.speed = .21 * r.uniform(.75, 1.35, n)
        self.edge = .66 + .55 * (noise(r, size, 4, 3) - .5) + .25 * (noise(r, size, 12, 2) - .5)
        neck = noise(r, size, 30, 2, .5)
        self.neck = (neck - neck.mean()) / neck.std()
        self.rim = self.edge - np.hypot(x, y * .9)

    def field(self, t):
        first, second = np.full(self.x.shape, 9., np.float32), np.full(self.x.shape, 9., np.float32)
        for (hx, hy), born, v in zip(self.holes, self.born, self.speed):
            if t > born:
                f = np.hypot(self.x - hx, self.y - hy) - v * (t - born)
                nearer = f < first
                second = np.where(nearer, first, np.minimum(second, f))
                first = np.where(nearer, f, first)
        rim = self.edge * (1 + .12 * t) - np.hypot(self.x0, self.y0 * .9)
        string = .019 * (1 - .15 * t) * np.clip(1 + (.10 + 1.9 * np.clip((t - .25) / .75, 0, 1) ** 1.4) * self.neck, -.6, 2.3) * np.clip(rim * 7 + .6, 0, 1)
        return np.where(first > 0, np.minimum(first, rim), np.minimum(string - (second - first) * .5, rim))


class Clump:
    """A clump of spray, some 12 cm across: a torn net of thin strings, drawn out along the way it flies (up in the picture), with fine
    drops all through it, of which in the end only drops are left. The clump is then about twice as wide, so its drops are drawn smaller in
    the later pictures: they keep their real sizes, 1 to 5 mm. The fine ones are drawn out a little along their way too."""

    def __init__(self, seed, size):
        r = np.random.default_rng(seed)
        self.size = size
        self.x, self.y = grid(size)
        self.net = Net(seed + 500, size)
        n = r.integers(5, 8)                                     # where the clump is dense
        a, d = r.uniform(0, 2 * np.pi, n), r.uniform(.05, .52, n)
        lobes = np.stack([d * np.cos(a), d * np.sin(a) * 1.1, r.uniform(.12, .30, n)], 1)
        k = 5200
        lobe = lobes[r.integers(n, size=k)]
        self.dx, self.dy = lobe[:, 0] + r.normal(0, 1, k) * lobe[:, 2], lobe[:, 1] + r.normal(0, 1, k) * lobe[:, 2] * 1.35
        self.dr = np.minimum(.0052 * (1 - r.random(k)) ** (-1 / 2.05), .036)
        self.go, self.last, self.free, self.fan = r.normal(0, .26, (k, 2)), r.random(k), r.random(k), r.uniform(.25, .9)

    def at(self, f):
        """f 0 (just torn) to 1 (only drops): how much of each pixel is covered, the height of the water there, and how white it is: a
        larger drop is clear, dark inside and bright at its rim."""
        size, px = self.size, 2 / self.size
        d = np.full((size, size), -9., np.float32)
        if f < .80:
            t = .60 + .32 * f / .80
            d = np.minimum(self.net.field(t), .030 - .012 * f)
            holes = noise(np.random.default_rng(7 + int(f * 100)), size, 40, 3, .6)
            holes = (holes - holes.mean()) / holes.std()
            wide = ndi.distance_transform_edt(d > 0) * px       # no wide sheets: they are torn through
            d = np.where(((wide > .022) & (holes < .15 + 1.6 * f)) | (holes < -1.5 + 3.4 * f), -.01, d)
        inside, round_ = ndi.distance_transform_edt(d > 0) * px, .022
        height = np.sqrt(np.maximum(round_ ** 2 - (round_ - np.minimum(inside, round_)) ** 2, 0)) * (d > 0)
        cover = np.clip(d / px * .8 + .5, 0, 1)
        white = np.ones_like(cover)
        there = (self.last < 1 - .62 * f) & (self.free < .55 + 1.2 * f)
        for x, y, r0, (gx, gy) in zip(self.dx[there], self.dy[there], self.dr[there], self.go[there]):
            long = 1 + 1.5 * (1 - f) ** 1.5 * min(.012 / r0, 1.2)
            x, y, r = x * (1 + .18 * f) + gx * f, y * (1 + .10 * f) + gy * f, r0 * (.86 - .36 * f)
            ry, rx = r * long ** .5, max(r / long ** .5, .55 * px)
            w = window(size, x, y, ry + 2 * px, 4)
            if w:
                Y = self.y[w] - y
                X = self.x[w] - x - (x * self.fan) / (y + 2.2) * Y  # the ways spread from below
                q = np.sqrt((X / rx) ** 2 + (Y / ry) ** 2)
                cover[w] = np.maximum(cover[w], np.clip((1 - q) * rx / px + .5, 0, 1))
                z = np.sqrt(np.maximum(1 - q * q, 0)) * min(rx, .03)
                bead = 1 - .26 * np.clip((r0 - .009) / .010, 0, 1) * np.clip(1 - q, 0, 1) ** .55
                white[w] = np.where(z > height[w], bead, white[w])
                height[w] = np.maximum(height[w], z)
        return cover, height, white


def halved(size, supersample):
    return lambda q: q.reshape(size, supersample, size, supersample, *q.shape[2:]).mean((1, 3))


def spray(columns=4, rows=8, size=256, seed=40, supersample=2):
    """Columns: four clumps; rows: eight moments of each. Colour, coverage, normals."""
    shape = (rows * size, columns * size)
    rgb, a, normal = np.ones((*shape, 3), np.float32), np.zeros(shape, np.float32), np.zeros((*shape, 2), np.float32)
    box = halved(size, supersample)
    for c in range(columns):
        clump = Clump(seed + c, size * supersample)
        for r in range(rows):
            cover, height, white = clump.at(r / (rows - 1))
            gy, gx = np.gradient(ndi.gaussian_filter(height, .7 * supersample / 2), 2 / (size * supersample))
            k = np.minimum(1, 2.6 / np.maximum(np.hypot(gx, gy), 1e-6))
            weight, w = np.maximum(cover, 1e-3), (slice(r * size, (r + 1) * size), slice(c * size, (c + 1) * size))
            a[w] = box(cover)
            thick = np.clip(height / .02, 0, 1)
            # nearly without a tint: light goes through many layers, and each would add its own
            for i, (thin, full) in enumerate(((.815, .935), (.830, .945), (.840, .950))):
                rgb[(*w, i)] = box(weight * white * (thin + (full - thin) * thick)) / box(weight)
            normal[w] = octahedral(box(np.stack([-gx * k, -gy * k, np.ones_like(gx)], -1) * weight[..., None]))
    return rgb, a, normal


def bubbles(columns=4, rows=4, size=256, seed=11, supersample=2):
    """Clusters of air bubbles, dense in the first row, few and small in the last. Coverage and normals."""
    shape = (rows * size, columns * size)
    a, normal = np.zeros(shape, np.float32), np.zeros((*shape, 2), np.float32)
    s, box = size * supersample, halved(size, supersample)
    px, (x0, y0) = 2 / s, grid(s)
    for c in range(columns):
        for row in range(rows):
            r, f = np.random.default_rng(seed + 97 * c + row), row / (rows - 1)
            cover, nx, ny, depth = (np.full((s, s), v, np.float32) for v in (0, 0, 0, -9))
            clumps = r.normal(0, .34, (int(5 + 3 * f), 2)) * [1, .9]
            for _ in range(int(1000 * (1 - f) ** 1.5 + 34)):
                x, y = clumps[r.integers(len(clumps))] + r.normal(0, .17 + .14 * f, 2)
                radius = min(.0085 * (1 - r.random()) ** (-1 / 1.5), .052 * (1 - .4 * f))
                z = r.uniform(-.2, .2)
                w = window(s, x, y, radius + px) if np.hypot(x, y) + radius <= .94 else None
                if w is None:
                    continue
                X, Y = (x0[w] - x) / radius, (y0[w] - y) / (radius * (1 - .28 * min(radius / .06, 1)))   # large ones are flattened
                edge = np.clip((1 - np.sqrt(X * X + Y * Y)) * radius / px + .5, 0, 1)
                front = (edge > .5) & (z > depth[w])
                cover[w] = np.maximum(cover[w], edge)
                nx[w], ny[w], depth[w] = np.where(front, X * .94, nx[w]), np.where(front, Y * .94, ny[w]), np.where(front, z, depth[w])
            n = np.stack([nx, ny, np.sqrt(np.maximum(1 - nx * nx - ny * ny, .05))], -1)
            w = (slice(row * size, (row + 1) * size), slice(c * size, (c + 1) * size))
            a[w], normal[w] = box(cover), octahedral(box(n * np.maximum(cover, 1e-3)[..., None]) + [0, 0, 1e-6])
    return a, normal


def quarters(size, draw):
    out = np.zeros((2 * size, 2 * size), np.float32)
    for c in range(4):
        out[(c // 2) * size:(c // 2 + 1) * size, (c % 2) * size:(c % 2 + 1) * size] = draw(c)
    return out


def mist(size=128, seed=3):
    """Four soft clouds, falling off to nothing well inside their squares."""
    x, y = grid(size)

    def one(c):
        r = np.random.default_rng(seed + c)
        a, b, w = noise(r, size, 3, 5, .55), noise(r, size, 3, 5, .55), noise(r, size, 2, 6, .6)
        body = np.clip(1 - np.hypot(x + .55 * (a - .5), (y + .55 * (b - .5)) * 1.08) / .88, 0, 1) ** .9
        cloud = np.clip(body * (.35 + 1.5 * (w - .28)), 0, 1) * smooth(1 - np.maximum(abs(x), abs(y)), 0, .14)
        return cloud / max(cloud.max(), 1e-6)
    return quarters(size, one)


def wet(size=128, seed=21):
    """Wet marks on the ground: a left and a right sole with the toes up, a spot with splashes round it, a puddle."""
    x, y = grid(size)

    def one(c):
        r = np.random.default_rng(seed + c)
        n, m = noise(r, size, 5, 4, .55) - .5, noise(r, size, 14, 3, .5) - .5
        if c < 2:
            s, Y = 1 if c else -1, y + .05 * n
            width = PchipInterpolator([-1, -.90, -.72, -.42, -.05, .25, .52, .70, .84, .92, 1], [0, .02, .36, .50, .40, .27, .33, .355, .28, .02, 0])(Y)
            middle = PchipInterpolator([-1, -.6, -.2, .25, .7, 1], [.10 * s, .07 * s, .02 * s, .09 * s, 0, 0])(Y)
            d = np.abs(x - middle) / np.maximum(width, 1e-3) + .22 * n + .16 * m
            touch = 1 - .62 * smooth(Y, .02, .16) * (1 - smooth(Y, .36, .48))    # it stands on its ball and its heel
            a = smooth(-d, -1.02, -.82) * (width > .02) * touch * (.80 + .55 * n)
        elif c == 2:
            a = smooth(-(np.hypot(x, y) / .60 + .22 * n + .10 * m), -1.02, -.86)
            for _ in range(9):
                t, q, k = r.uniform(0, 2 * np.pi), r.uniform(.66, .88), r.uniform(.03, .08)
                a = np.maximum(a, smooth(-np.hypot(x - q * np.cos(t), y - q * np.sin(t)) / k, -1.1, -.8))
        else:
            a = smooth(-(np.hypot(x, y) / .78 + .62 * n + .10 * m), -1.0, -.88)
        return np.clip(a, 0, 1) * smooth(1 - np.maximum(abs(x), abs(y)), .01, .06)
    return quarters(size, one)


# ------------------------------------------------------------------------------------------------ files

def half(a):
    return a.reshape(a.shape[0] // 2, 2, a.shape[1] // 2, 2, *a.shape[2:]).mean((1, 3))


def dds(blocks, width, height, dxgi=None):
    head = struct.pack('<4sIIIIIII44x', b'DDS ', 124, 0x1 | 0x2 | 0x4 | 0x1000 | 0x20000 | 0x80000, height, width, len(blocks[0]), 0, len(blocks))
    head += struct.pack('<II4sIIIII', 32, 4, b'DX10' if dxgi else b'DXT5', 0, 0, 0, 0, 0) + struct.pack('<IIIII', 0x1000 | 0x8 | 0x400000, 0, 0, 0, 0)
    return head + (struct.pack('<IIIII', dxgi, 3, 0, 1, 0) if dxgi else b'') + b''.join(blocks)


def bc3(rgba):
    out = io.BytesIO()
    Image.fromarray(rgba, 'RGBA').save(out, 'DDS', pixel_format='DXT5')
    return out.getvalue()[128:]


def bc4(channel):
    """One 8-bit channel, eight values between each block's ends."""
    h, w = channel.shape
    b = channel.reshape(h // 4, 4, w // 4, 4).transpose(0, 2, 1, 3).reshape(-1, 16).astype(np.int32)
    hi, lo = b.max(1), b.min(1)
    span = np.maximum(hi - lo, 1)
    code = np.array([1, 7, 6, 5, 4, 3, 2, 0])[((b - lo[:, None]) * 14 + span[:, None]) // (2 * span[:, None])]
    code[hi == lo] = 0
    bits = np.zeros(len(b), np.uint64)
    for i in range(16):
        bits |= code[:, i].astype(np.uint64) << np.uint64(3 * i)
    out = np.zeros((len(b), 8), np.uint8)
    out[:, 0], out[:, 1] = hi, lo
    for i in range(6):
        out[:, 2 + i] = (bits >> np.uint64(8 * i)) & np.uint64(255)
    return out


def colour_dds(rgb, a, reference=REFERENCE):
    """Colour and coverage as BC3. Each smaller picture covers the same share of its pixels as the first (reference: the alpha test), so
    that fine strings do not vanish with distance; reference None: a plain see-through picture."""
    want, blocks = (a > reference).mean() if reference else 0, []
    c, al, mean = rgb * a[..., None], a, (rgb.mean((0, 1)) * 255).astype(np.uint8)
    while True:
        scale = 1.
        if reference and blocks:
            lo, scale = .05, 20.
            for _ in range(30):
                mid = (lo + scale) / 2
                lo, scale = (mid, scale) if (al * mid > reference).mean() < want else (lo, mid)
        im = np.zeros((*al.shape, 4), np.uint8)
        im[..., :3] = np.clip(c / np.maximum(al, 1e-3)[..., None], 0, 1) * 255 + .5
        im[..., :3][al < .004] = mean
        im[..., 3] = np.clip(al * scale, 0, 1) * 255 + .5
        blocks.append(bc3(im))
        if min(al.shape) <= 4:
            return dds(blocks, a.shape[1], a.shape[0])
        c, al = half(c), half(al)


def normal_dds(n):
    blocks, m = [], n
    while True:
        q = (np.clip(m, 0, 1) * 255 + .5).astype(np.uint8)
        blocks.append(np.concatenate([bc4(q[..., 0]), bc4(q[..., 1])], 1).tobytes())
        if min(m.shape[:2]) <= 4:
            return dds(blocks, n.shape[1], n.shape[0], 83)
        m = half(m)


def vtf(bgra, repeats):
    """A BGRA8888 texture with mips that ignores Texture Detail (NOLOD): the renderer knows it by the hash of its first picture."""
    size, mips, m = bgra.shape[0], [], bgra.astype(np.float32)
    while True:
        mips.append((m + (.5 if m.shape[0] < size and not repeats else 0)).astype(np.uint8).tobytes())
        if m.shape[0] == 1:
            break
        m = half(m)
    light = .5 if repeats else 1.
    head = b'VTF\0' + struct.pack('<III', 7, 2, 80) + struct.pack('<HHIHH4x3f4xfiBiBBH', size, size, 0x2200 | (0 if repeats else 0xC), 1, 0,
                                                                  light, light, light, 1.0, 12, len(mips), -1, 0, 0, 1)
    return head.ljust(80, b'\0') + b''.join(reversed(mips)), '%016X' % xxhash.xxh64(mips[0]).intdigest()


def tag(name):
    """A small texture nobody sees: its hash leads the renderer to the material of the mod."""
    rng = np.random.default_rng(zlib.crc32(('rtx_water/' + name).encode()))
    im = rng.integers(0, 48, (16, 16, 4), dtype=np.uint8)
    im[..., 3] = 255
    top, m, mips = im.tobytes(), im, []
    while True:
        mips.append(m.tobytes())
        if m.shape[0] == 1:
            break
        m = half(m).astype(np.uint8)
    head = b'VTF\0' + struct.pack('<III', 7, 2, 80) + struct.pack('<HHIHH4x3f4xfiBiBBH', 16, 16, 0x2200, 1, 0, .5, .5, .5, 1.0, 12, 5, -1, 0, 0, 1)
    return head.ljust(80, b'\0') + b''.join(reversed(mips)), '%016X' % xxhash.xxh64(top).intdigest()


def make(out, only=None):
    """Writes everything under `out`; returns {tag: (hash, crc)}."""
    tags, textures = out / 'materials' / 'rtx_water', out / 'textures'
    tags.mkdir(parents=True, exist_ok=True)
    textures.mkdir(parents=True, exist_ok=True)
    found = {}
    if not only or 'spray' in only:
        rgb, a, n = spray()
        (textures / 'spray_a.dds').write_bytes(colour_dds(rgb, a))
        (textures / 'spray_n.dds').write_bytes(normal_dds(half(n)))      # half the size: the drops' shape, not their outline
    if not only or 'air' in only:
        a, n = bubbles()
        (textures / 'air_a.dds').write_bytes(colour_dds(np.ones((*a.shape, 3), np.float32) * np.float32([.95, .96, .965]), a))
        (textures / 'air_n.dds').write_bytes(normal_dds(half(n)))
    if not only or 'wet' in only:
        a = wet()
        (textures / 'wet_a.dds').write_bytes(colour_dds(np.full((*a.shape, 3), .012, np.float32), a * .62, None))
    for name in ('w_spray', 'w_air', 'w_wet'):
        data, found[name] = tag(name)
        (tags / f'{name}.vtf').write_bytes(data)
        found[name] = (found[name], zlib.crc32(data))
    a = mist()
    im = np.full((*a.shape, 4), 255, np.uint8)
    im[..., 3] = (np.clip(a, 0, 1) * 255 + .5).astype(np.uint8)
    data, h = vtf(im, False)
    (tags / 'w_mist.vtf').write_bytes(data)
    found['w_mist'] = (h, zlib.crc32(data))
    return found


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--out', type=Path, required=True, help='the folder to write materials/rtx_water/*.vtf and textures/*.dds into')
    parser.add_argument('--only', action='append', choices=('spray', 'air', 'wet'), help='these pictures only (the tags are always written)')
    args = parser.parse_args(argv)
    print(json.dumps({name: {'hash': '0x' + h, 'crc': crc} for name, (h, crc) in make(args.out, args.only).items()}, indent=1))
    return 0


if __name__ == '__main__':
    sys.exit(main())
