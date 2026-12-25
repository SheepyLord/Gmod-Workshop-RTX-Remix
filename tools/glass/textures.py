"""Draws the glass part's textures (cracks, stars, crushed glass, broken edges, crumbs ...) and encodes them for Remix.

Everything comes from numpy with fixed seeds: nothing is downloaded, nothing is a photograph. The encoder is the NVTT exporter
that the RTX Remix Toolkit installs; the slow waviness of window glass is written here, as 16 bits a channel, because 8 bits
cannot hold slopes of a tenth of a degree.

    python tools/glass/textures.py --out <folder> [--only name ...] [--png]     --png keeps the pictures beside the .dds
"""
from __future__ import annotations

import argparse
import os
import struct
import subprocess
import sys
from pathlib import Path

import numpy as np
from PIL import Image
from scipy import ndimage

TOOLKIT = Path(os.environ.get('RPAI_REMIX_TOOLKIT', r'C:\Program Files\NVIDIA Corporation\RTX Remix'))
CUT = ['--scale-alpha', '--alpha-threshold', '127']  # smaller mips keep as much of a cut-out picture as the largest shows
ENCODE = {'a': ['--format', 'bc7', '--mip-gamma-correct'], 'n': ['--format', 'bc5', '--no-mip-gamma-correct'],
          'r': ['--format', 'bc4', '--no-mip-gamma-correct'], 'm': ['--format', 'bc4', '--no-mip-gamma-correct']}


def octahedral(x: np.ndarray, y: np.ndarray, z: np.ndarray) -> np.ndarray:
    """Tangent-space normals (z out of the surface, y down the picture) as Remix's hemispherical octahedral pair, 0 to 1."""
    s = np.abs(x) + np.abs(y) + np.abs(z)
    x, y = x / s, y / s
    return np.stack([(x + y) * .5 + .5, (x - y) * .5 + .5], -1)


def from_slope(gx: np.ndarray, gy: np.ndarray) -> np.ndarray:
    length = np.sqrt(gx * gx + gy * gy + 1)
    return octahedral(-gx / length, -gy / length, 1 / length)


def dds16(pair: np.ndarray) -> bytes:
    """A DDS of two 16-bit channels (DXGI R16G16_UNORM) with its mips."""
    mips, level = [], pair.astype(np.float64)
    while True:
        mips.append(np.clip(level * 65535 + .5, 0, 65535).astype('<u2').tobytes())
        if level.shape[0] == 1:
            break
        level = (level[::2, ::2] + level[1::2, ::2] + level[::2, 1::2] + level[1::2, 1::2]) / 4
    h, w = pair.shape[:2]
    head = struct.pack('<4s7I44x', b'DDS ', 124, 0x1 | 0x2 | 0x4 | 0x8 | 0x1000 | 0x20000, h, w, w * 4, 0, len(mips))
    head += struct.pack('<2I4s5I', 32, 4, b'DX10', 0, 0, 0, 0, 0) + struct.pack('<5I', 0x1000 | 0x8 | 0x400000, 0, 0, 0, 0)
    return head + struct.pack('<5I', 35, 3, 0, 1, 0) + b''.join(mips)


def tile_noise(rng, shape, cells, octaves=1, fall=.5):
    """Smooth noise that repeats at the picture's edges, about -1 to 1. cells: how many bumps fit (down, across)."""
    out = np.zeros(shape)
    for o in range(octaves):
        cy, cx = cells[0] << o, cells[1] << o
        grid = np.pad(rng.standard_normal((cy, cx)), 3, mode='wrap')
        y = (np.arange(shape[0]) + .5) / shape[0] * cy + 2.5
        x = (np.arange(shape[1]) + .5) / shape[1] * cx + 2.5
        out += ndimage.map_coordinates(grid, np.meshgrid(y, x, indexing='ij'), order=3) * fall ** o
    return out


def save(folder: Path, name: str, kind: str, picture: np.ndarray, keep: bool, more=()) -> None:
    """picture: floats 0 to 1, (h, w), (h, w, 2) for normals, (h, w, 3 or 4) for colour."""
    p = np.clip(picture * 255 + .5, 0, 255).astype(np.uint8)
    if kind == 'n':
        p = np.dstack([p, np.zeros(p.shape[:2], np.uint8)])
    png, dds = folder / f'{name}.{kind}.png', folder / f'{name}.{kind}.rtex.dds'
    Image.fromarray(p).save(png)
    tool = TOOLKIT / 'exts/omni.flux.resources/deps/tools/nvtt/nvtt_export.exe'
    done = subprocess.run([str(tool), str(png), '--output', str(dds), *ENCODE[kind], *more], capture_output=True, text=True, stdin=subprocess.DEVNULL)
    if done.returncode or not dds.is_file():
        raise RuntimeError(f'nvtt_export failed for {png.name}: {done.stdout[-300:]}{done.stderr[-300:]}')
    if not keep:
        png.unlink()
    print(f'{dds.name}: {p.shape[1]} x {p.shape[0]}, {dds.stat().st_size // 1024} KB', flush=True)


# ------------------------------------------------------------------ the pictures

def wave(folder, keep):
    """Rolled and floated glass is never quite flat: long soft waves in one direction, a little unrest across. 64 units a repeat."""
    n, rng = 256, np.random.Generator(np.random.PCG64(11))
    y, x = np.mgrid[0:n, 0:n] / n
    gx = np.zeros((n, n)); gy = np.zeros((n, n))
    for kx, ky, degrees in ((2, 0, .10), (3, 1, .09), (5, -1, .07), (1, 2, .05), (7, 2, .05), (4, -5, .035), (11, 3, .03)):
        phase = rng.random() * 2 * np.pi
        slope = np.tan(np.radians(degrees)) * np.cos(2 * np.pi * (kx * x + ky * y) + phase)
        length = np.hypot(kx, ky)
        gx += slope * kx / length; gy += slope * ky / length
    (folder / 'wave.n.rtex.dds').write_bytes(dds16(from_slope(gx, gy)))
    print('wave.n.rtex.dds: 256 x 256, 16 bits, steepest %.2f degrees' % np.degrees(np.arctan(np.hypot(gx, gy).max())))


def facets(rng, shape, cells, tilt, seedy=1.0):
    """Flat facets, each tilted its own way (degrees): a jittered cell pattern that repeats. Returns slopes and the cell's number."""
    h, w = shape
    cy, cx = cells
    py = (np.arange(cy)[:, None] + .5 + (rng.random((cy, cx)) - .5) * seedy) / cy * h
    px = (np.arange(cx)[None, :] + .5 + (rng.random((cy, cx)) - .5) * seedy) / cx * w
    y, x = np.mgrid[0:h, 0:w] + .5
    iy, ix = (y / h * cy).astype(int), (x / w * cx).astype(int)
    best, own = np.full(shape, 1e9), np.zeros(shape, int)
    second = np.full(shape, 1e9)
    for dy in (-1, 0, 1):
        for dx in (-1, 0, 1):
            jy, jx = iy + dy, ix + dx
            sy, sx = py[jy % cy, jx % cx] + (jy // cy) * h, px[jy % cy, jx % cx] + (jx // cx) * w
            d = (sy - y) ** 2 + (sx - x) ** 2
            closer = d < best
            second = np.where(closer, best, np.minimum(second, d))
            own = np.where(closer, (jy % cy) * cx + jx % cx, own)
            best = np.minimum(best, d)
    angle = rng.random(cy * cx) * 2 * np.pi
    steep = np.tan(np.radians(tilt * np.sqrt(rng.random(cy * cx))))
    return (steep * np.cos(angle))[own], (steep * np.sin(angle))[own], own, np.sqrt(second) - np.sqrt(best)


def ribbons(rng, count):
    """Rows of cracks above one another, 64 units long (they repeat) and 1.5 units wide each. A crack is a hairline, and to one
    side of it one sees its own face, for it never runs straight through the glass: a mirror with fine lines across it, now to
    this side, now to that, wide where it leans much. Here and there a shell has sprung off. The line itself never ends."""
    w, row = 2048, 64
    alpha, gx, gy = [], [], []
    for r in range(count):
        x = np.arange(w)
        y = np.arange(row)[:, None] + .5
        middle = row / 2 + tile_noise(rng, (1, w), (1, 24), 2)[0] * 1.2
        off = y - middle
        d = np.abs(off)
        hair = np.clip(1.35 - d + .5, 0, 1) * np.clip(.88 + .25 * tile_noise(rng, (1, w), (1, 60), 3)[0], .55, 1)
        lean = 9.0 * tile_noise(rng, (1, w), (1, 17), 2)[0]                                     # how far the face shows, and to which side
        lean = np.sign(lean) * (1 + 23 * np.tanh(np.clip((1 + np.abs(lean)) * (1 + .35 * tile_noise(rng, (1, w), (1, 260), 2)[0]), 0, None) / 23))
        t = off / lean
        lines = tile_noise(rng, (row, w), (2, 560), 2)                                         # across the crack
        face = ((t > 0) & (t < 1)) * np.clip((.62 + .30 * lines) * (1.15 - .75 * np.clip(t, 0, 1)), .12, .95)
        a = np.maximum(hair, face)
        fx, fy, own, _ = facets(rng, (row, w), (3, 420), 20)
        sx, sy = fx * .9 + .22 * lines, fy * .5 + np.tan(np.radians(24)) * np.sign(lean) * ((t > 0) & (t < 1))
        for _ in range(11):                                                                    # shells, with ripples round where they sprang from
            cx, long, far = rng.random() * w, 7 + 22 * rng.random() ** 1.5, 4 + 13 * rng.random() ** 1.5
            dx = (x - cx + w / 2) % w - w / 2
            here = off * -np.sign(lean[int(cx)])
            inside = ((dx / long) ** 2 + (here / far) ** 2 < 1) & (here > 0)
            q = np.sqrt(dx * dx + here * here) + 1e-3
            wave = np.sin(2 * np.pi * q / 4.6 + rng.random() * 6)
            a = np.where(inside, np.maximum(a, .46 + .30 * wave), a)
            sx = np.where(inside, (.30 * wave + .35) * dx / q, sx); sy = np.where(inside, (.30 * wave + .35) * off / q, sy)
        a[[0, 1, row - 2, row - 1]] = 0
        alpha.append(a); gx.append(sx); gy.append(sy)
    return np.vstack(alpha), np.vstack(gx), np.vstack(gy)


def polyline(canvas, points, width, value):
    """Adds a soft line of changing width (one number a point, in texels) to the canvas."""
    h, w = canvas.shape
    for (x0, y0), (x1, y1), w0, w1, v0, v1 in zip(points, points[1:], width, width[1:], value, value[1:]):
        reach = max(w0, w1) + 1.5
        lx, hx = int(max(0, min(x0, x1) - reach)), int(min(w, max(x0, x1) + reach + 1))
        ly, hy = int(max(0, min(y0, y1) - reach)), int(min(h, max(y0, y1) + reach + 1))
        if lx >= hx or ly >= hy:
            continue
        y, x = np.mgrid[ly:hy, lx:hx] + .5
        dx, dy = x1 - x0, y1 - y0
        t = np.clip(((x - x0) * dx + (y - y0) * dy) / max(1e-6, dx * dx + dy * dy), 0, 1)
        d = np.hypot(x - x0 - t * dx, y - y0 - t * dy)
        spot = np.clip(w0 + (w1 - w0) * t - d + .5, 0, 1) * (v0 + (v1 - v0) * t)
        canvas[ly:hy, lx:hx] = np.maximum(canvas[ly:hy, lx:hx], spot)


def stars(rng):
    """Four stars side by side, each 18 units wide: hairlines from the impact, short arcs between them near the middle, chips."""
    n = 512
    alpha, sx, sy = np.zeros((n, 4 * n)), np.zeros((n, 4 * n)), np.zeros((n, 4 * n))
    for k in range(4):
        c, centre = np.zeros((n, n)), n / 2
        rays = 15 + k * 4
        at = np.sort((np.arange(rays) + rng.random(rays) * .8) / rays * 2 * np.pi)
        ends = np.where(rng.random(rays) < .35, .9, .28 + .5 * rng.random(rays)) * centre * .98
        for a, end in zip(at, ends):
            r = np.linspace(5, end, 26)
            bend = a + np.cumsum(rng.standard_normal(26)) * .012
            fade = np.clip(1 - (r / end) ** 1.6, 0, 1)
            polyline(c, list(zip(centre + r * np.cos(bend), centre + r * np.sin(bend))), .35 + 1.5 * fade * (.6 + .8 * rng.random()), .35 + .65 * fade)
        for ring, share in ((.085, .85), (.15, .5), (.25, .3), (.4, .14)):
            for i in range(rays):
                if rng.random() > share:
                    continue
                a0, a1 = at[i], at[(i + 1) % rays] + (2 * np.pi if i == rays - 1 else 0)
                r = ring * centre * (1 + .22 * rng.standard_normal())
                t = np.linspace(a0, a1, 7)
                rr = r * (1 + .05 * np.sin(np.linspace(0, np.pi, 7)) * rng.choice([-1, 1]))
                polyline(c, list(zip(centre + rr * np.cos(t), centre + rr * np.sin(t))), np.full(7, .5 + .9 * rng.random()), np.full(7, .55 + .4 * rng.random()))
        y, x = np.mgrid[0:n, 0:n] + .5 - centre
        far = np.hypot(x, y)
        fx, fy, own, _ = facets(rng, (n, n), (80, 80), 30)
        wide = np.clip(tile_noise(rng, (n, n), (14, 14), 2), -1, 2)
        chips = (rng.random(own.max() + 1)[own] < np.clip(1.35 - far / (26 + 8 * wide), 0, 1)).astype(float)
        c = np.maximum(c, chips * .95)
        c[:3] = c[-3:] = 0; c[:, :3] = c[:, -3:] = 0
        alpha[:, k * n:k * n + n] = c; sx[:, k * n:k * n + n] = fx; sy[:, k * n:k * n + n] = fy
    return alpha, sx, sy


def crack(folder, keep):
    """Everything a crack is drawn with, in one picture, so that a cracked pane is one draw: four ribbons (the upper quarter),
    four stars (the middle half), four more ribbons."""
    parts = [ribbons(np.random.Generator(np.random.PCG64(21)), 4), stars(np.random.Generator(np.random.PCG64(33))),
             ribbons(np.random.Generator(np.random.PCG64(22)), 4)]
    a, gx, gy = (np.vstack([p[i] for p in parts]) for i in range(3))
    save(folder, 'crack', 'a', np.dstack([np.ones_like(a)] * 3 + [a]), keep)
    save(folder, 'crack', 'n', from_slope(gx, gy), keep)




def crush(folder, keep):
    """Four heaps of white grains (2 x 2): what is left where something hit the glass. The upper two have the hole a bullet
    makes in their middle, a sixth of their size; a blunt blow leaves the lower two."""
    n = 256
    rng = np.random.Generator(np.random.PCG64(44))
    colour, alpha, sx, sy = np.zeros((2 * n, 2 * n, 3)), np.zeros((2 * n, 2 * n)), np.zeros((2 * n, 2 * n)), np.zeros((2 * n, 2 * n))
    for k in range(4):
        y, x = np.mgrid[0:n, 0:n] + .5 - n / 2
        far = np.hypot(x, y) / (n / 2)
        rough = tile_noise(rng, (n, n), (9, 9), 3)
        angle = np.arctan2(y, x)
        rays = .16 * np.cos(angle * (7 + k) + rng.random() * 6) + .09 * np.cos(angle * (13 + 2 * k) + rng.random() * 6)
        fx, fy, own, gap = facets(rng, (n, n), (60, 60), 38)
        pick = rng.random(own.max() + 1)[own]
        inside = 1 - far / np.maximum(.62 + rays + .16 * rough, .2)
        a = ((pick < np.clip(inside * 2.4, 0, 1)) & (gap > .35)).astype(float)
        if k < 2:
            a[far < .155 + .03 * np.clip(rough, -1, 1)] = 0
        shade = .72 + .22 * rng.random(own.max() + 1)[own]
        oy, ox = (k // 2) * n, (k % 2) * n
        colour[oy:oy + n, ox:ox + n] = np.dstack([shade * .95, shade, shade * .985])
        alpha[oy:oy + n, ox:ox + n] = a; sx[oy:oy + n, ox:ox + n] = fx; sy[oy:oy + n, ox:ox + n] = fy
    save(folder, 'crush', 'a', np.dstack([colour, alpha]), keep, CUT)
    save(folder, 'crush', 'n', from_slope(sx, sy), keep)


def craze(folder, keep):
    """Tempered glass that has let go and still stands, 24 units a repeat. Its dice, about four tenths of a unit, still lie face to face, so the sheet
    is a mirror yet, a little shaken: a die leans a degree or two, one in fourteen a good deal, and that one flashes. One sees through every die; what
    makes the sheet white is the net of cracks between them. They are not alike: a few long ones run through it, shorter ones branch between
    those, and the fine ones make the dice. From afar the fine net is a white veil, and the long cracks stay. The alpha is how white it is there."""
    n = 1024
    rng = np.random.Generator(np.random.PCG64(55))
    bend_y, bend_x = (tile_noise(rng, (n, n), (9, 9), 3, .55) * 7 for _ in 'yx')                  # no crack is straight
    y, x = np.mgrid[0:n, 0:n]

    def away(gap):
        """How far the nearest crack is, in texels: the gap between a die and the next grows slower where their middles lie close."""
        gy, gx = np.gradient(gap)
        return gap / np.clip(ndimage.maximum_filter(np.hypot(gx, gy), 5, mode='wrap'), .25, 2)

    fx, fy, own, gap = facets(rng, (n, n), (60, 60), 1, .96)
    some = rng.random((3, own.max() + 1))
    lean = np.where(some[0] < .07, 6 + 9 * some[1], 1.7 * some[1])                              # degrees
    fx, fy = fx * lean[own], fy * lean[own]
    cloud = np.clip(.5 + .42 * tile_noise(rng, (n, n), (4, 4), 3), 0, 1)                        # whiter here, clearer there
    wide = 1.1 + 1.0 * np.clip(tile_noise(rng, (n, n), (90, 90), 1), -.5, 1.6)                   # a crack is seen from the side, now more, now less
    line = np.clip(wide - away(gap), 0, 1) * (.44 + .42 * cloud)
    for cells, width, strength in ((17, 1.8, .85), (6, 3.0, .97)):                              # the branches, the long ones
        far = away(facets(rng, (n, n), (cells, cells), 1, 1.0)[3])
        far = ndimage.map_coordinates(far, [y + bend_y, x + bend_x], order=1, mode='grid-wrap')
        fade = np.clip(.55 + .75 * tile_noise(rng, (n, n), (cells, cells), 2), 0, 1)               # they peter out
        line = np.maximum(line, np.clip(width * (.4 + .6 * fade) - far, 0, 1) * strength * (.3 + .7 * fade))
    haze = np.select([some[2] < .03, some[2] < .22], [.55, .19], .045)[own] * (.5 + cloud)
    alpha = np.clip(np.maximum(line, haze), .02, .96)
    save(folder, 'craze', 'a', np.dstack([np.where(line > haze, .95, .86)[..., None] * np.array([.95, 1, .985]), alpha]), keep)
    gy, gx = np.gradient(ndimage.gaussian_filter(np.clip(line * 1.6, 0, 1), .8, mode='wrap'))
    save(folder, 'craze', 'n', from_slope(fx + .35 * gx, fy + .35 * gy), keep)


def pile(folder, keep):
    """Broken glass on a floor, seen from above, three pictures side by side, cut out piece by piece so that they thin out into
    single pieces; no outline is round. A heap of dice of tempered glass (34 units wide), close together in the middle, dark between
    them. Splinters and grains of window glass (48 units), thin everywhere. Dice that ran out over the floor (44 units): they lie
    close where their clump came down, a fifth of the way in from the left, and scatter to the right in fingers."""
    n = 1024
    rng = np.random.Generator(np.random.PCG64(91))
    y, x = (np.mgrid[0:n, 0:n] + .5) / (n / 2) - 1
    far, round_ = np.hypot(x, y), np.arctan2(y, x)
    drift = tile_noise(rng, (n, n), (6, 6), 3)

    def ragged(least, most):
        """How far out the glass goes, by direction: a sum of waves, never a circle."""
        w = sum(a * np.sin(k * round_ + rng.random() * 6.283) for k, a in ((1, .8), (2, 1.), (3, .8), (5, .5), (7, .35), (11, .2)))
        return least + (most - least) * (w - w.min()) / (w.max() - w.min())

    def dice(cells, chance):
        """Each die is there or not as a whole: what counts is where its middle lies."""
        fx, fy, own, gap = facets(rng, (n, n), (cells, cells), 30, .95)
        many = own.max() + 1
        on = (rng.random(many) < ndimage.mean(np.clip(chance, 0, 1), own, np.arange(many)))[own]
        crowd = ndimage.gaussian_filter(on.astype(float), 14)
        tone = (.42 + .50 * rng.random(many) ** .8)[own] * (1 + .10 * drift)
        shade = np.clip(tone * (.30 + .70 * np.clip(gap / 2.4, 0, 1)), 0, 1)
        return (np.dstack([shade * .92, shade, shade * .965, on & ((gap > 1.1) | (crowd > .80))]), fx, fy,
                np.where(rng.random(many) < .10, .85, .0)[own])

    out = far / ragged(.66, .99)
    heap = dice(84, (np.clip((1 - out) * 2.0, 0, 1) ** 1.3 * (1 + .35 * drift)) * (far < .97))
    # The run: s from the clump (0) to the last die (1), across from the middle of the stream (0) to its bank (1).
    s = (x + .60) / 1.52
    fingers = tile_noise(rng, (n, n), (11, 4), 2)
    bank = np.maximum((.26 + .40 * np.clip(s, 0, 1) ** .7) * (1 + .16 * tile_noise(rng, (n, n), (2, 4), 2)), .12)
    across = np.abs(y - .08 * np.sin(2.6 * s + 1)) / bank
    stream = np.clip(1.05 - s, 0, 1) ** 1.9 * np.clip(1.2 - across ** 1.5, 0, 1) * np.clip(1 + .38 * fingers + .30 * drift, .1, 2)
    clump = np.clip((1 - np.hypot((x + .50) * .8, y * 1.2) / ragged(.26, .46)) * 1.6, 0, 1) ** 1.2
    run = dice(108, np.maximum(clump, np.where(s > 0, stream, 0)) * (np.maximum(np.abs(x), np.abs(y)) < .97))

    colour, there, sx, sy, metal = np.zeros((n, n, 3)), np.zeros((n, n), bool), np.zeros((n, n)), np.zeros((n, n)), np.zeros((n, n))
    out = far / ragged(.60, 1.0)
    for cells, share, small in ((330, .34, .55), (150, .19, .38), (64, .085, .22)):
        fx, fy, own, gap = facets(rng, (n, n), (cells, cells), 32)
        many = own.max() + 1
        pick, size = rng.random(many)[own], rng.random(many)[own]
        dense = share * np.clip(1.2 * np.exp(-(out / .45) ** 2) + .45 * np.exp(-(out / .80) ** 4), 0, 2) * np.clip(1 + .8 * drift, .1, 2) * (far < .97)
        new = (pick < dense) & (gap > n / cells * small * size)
        light = .70 + .28 * size
        colour = np.where(new[..., None], np.dstack([light * .93, light, light * .97]), colour); there |= new
        sx, sy = np.where(new, fx, sx), np.where(new, fy, sy)
        metal = np.where(new, np.where(rng.random(many)[own] < .10, .9, 0), metal)
    bed = (np.dstack([colour, there.astype(float)]), sx, sy, metal)
    a, nx, ny, m = (np.concatenate([q[k] for q in (heap, bed, run)], 1) for k in range(4))
    save(folder, 'pile', 'a', a, keep, CUT)
    save(folder, 'pile', 'n', from_slope(nx, ny), keep)
    save(folder, 'pile', 'm', m, keep)


def edge(folder, keep):
    """Broken glass from its side, u along it, 16 units a repeat. The upper half is the wall, v through the thickness: a smooth
    mirror near one face, curved ribs, fine lines that run across towards the other; greener where one looks through more glass.
    The lower half is cut out: the flakes that a face has lost along the edge (v .5 the edge, 1 as far in as they reach), shells
    with ripples round the point they sprang from, white, for their surface is rough."""
    h, w = 64, 1024
    rng = np.random.Generator(np.random.PCG64(66))
    v, u = (np.mgrid[0:h, 0:w] + .5) / np.array([h, w])[:, None, None]
    sweep = u * 44 + .55 * np.sqrt(np.clip(v, 0, 1)) + .30 * tile_noise(rng, (h, w), (2, 30), 2)
    rib = np.sin(2 * np.pi * sweep) * (.25 + .75 * v)
    fine = tile_noise(rng, (h, w), (3, 330), 2) * np.clip(v * 1.6 - .3, 0, 1)
    height = .9 * rib + .75 * fine + 1.6 * tile_noise(rng, (h, w), (1, 26), 2)
    gy, gx = np.gradient(np.pad(height, ((0, 0), (4, 4)), mode='wrap'))
    gx, gy = gx[:, 4:-4] * 1.1, gy[:, 4:-4] * .8 + np.tan(np.radians(22)) * (v - .5) * 2       # the corners are worn round
    long = tile_noise(rng, (h, w), (1, 7), 2)                                                 # it lights up for a hand's breadth and is dark again
    depth = np.clip(.50 + .55 * long + .20 * tile_noise(rng, (h, w), (2, 50), 2), 0, 1)[..., None]
    wall = (1 - depth) * np.array([.80, .93, .88]) + depth * np.array([.09, .25, .185])
    rough = np.clip(.14 + .20 * v + .10 * tile_noise(rng, (h, w), (3, 80), 2), .07, .6)

    x = u * 16                                                                                # units along the edge
    y = v * .46                                                                               # units in from it (shape.lua's BAND)
    hair = np.clip(.45 + 2.4 * tile_noise(rng, (1, w), (1, 11), 2), 0, 1)                      # a hair of it here and there, never all along
    reach = (.055 + .03 * np.clip(tile_noise(rng, (1, w), (1, 90), 2), -1, 1.5)) * hair * np.ones((h, 1))
    alpha = (y < reach).astype(float)
    fx, fy, own, _ = facets(rng, (h, w), (7, 220), 22)
    sx, sy = fx.copy(), fy.copy()
    tone = .80 + .16 * rng.random(own.max() + 1)[own]
    for k in range(15):                                                                        # in groups: long stretches have none
        cx, wide, far = (k % 5) * 3.2 + 1.5 * rng.random() ** 1.5, .10 + .62 * rng.random() ** 2.2, .06 + .32 * rng.random() ** 1.7
        dx = (x - cx + 8) % 16 - 8
        shell = (dx / wide) ** 2 + (y / far) ** 2
        inside = shell < 1 + .25 * tile_noise(rng, (h, w), (3, 120), 1)
        r = np.sqrt(dx * dx + y * y) + 1e-3
        wave = .30 * np.sin(2 * np.pi * r * (7 + 5 * rng.random()) + rng.random() * 6) + .32 * np.sqrt(np.clip(shell, 0, 1))
        alpha = np.where(inside, 1, alpha)
        sx = np.where(inside, wave * dx / r + .3 * fx, sx); sy = np.where(inside, wave * y / r + .3 * fy, sy)
        tone = np.where(inside, .72 + .26 * rng.random() + .06 * np.sin(2 * np.pi * r * 9), tone)
    alpha[0], alpha[-1] = 1, 0
    flakes = np.dstack([tone * .93, tone, tone * .97, alpha])
    save(folder, 'edge', 'a', np.vstack([np.dstack([wall, np.ones((h, w))]), flakes]), keep, CUT)
    save(folder, 'edge', 'n', from_slope(np.vstack([gx, sx]), np.vstack([gy, sy])), keep)
    save(folder, 'edge', 'r', np.vstack([rough, np.clip(.24 + .5 * (1 - tone), .12, .6)]), keep)


def crumb(folder, keep):
    """The looks of a crumb. A band across the middle, four fields of one value, for splinters: white (it has a rough side), green in its depth, a
    mirror that shows the sky, and glitter: a mirror a little blind, so that one in thirty throws a lamp at whoever looks, not one in a thousand.
    Above and below it eight sides of a die, no two alike (grains.cpp): one looks into dark clear depth, into green, into the light that comes
    in on the far side; the corners are worn white, a face within the die shows as a bend in the light. That is what tells glass from sugar."""
    n = 512
    rng = np.random.Generator(np.random.PCG64(77))
    colour, metal, rough = np.zeros((n, n, 3)), np.zeros((n, n)), np.zeros((n, n))
    white = np.array([.95, .985, .965])
    for k, (c, m, r) in enumerate([((.90, .965, .94), 0, .30), ((.68, .87, .80), 0, .10), ((.96, .99, .98), 1, .045), ((.95, .985, .97), 1, .22)]):
        at = np.s_[n // 4:n * 3 // 4, k * n // 4:(k + 1) * n // 4]
        colour[at], metal[at], rough[at] = c, m, r
    y, x = (np.mgrid[0:n // 4, 0:n // 4] + .5) / (n / 4)
    a, b = np.clip((x - .24) / .52, 0, 1), np.clip((y - .26) / .48, 0, 1)                      # what a side shows of its field (grains.cpp, side)
    # Where one looks into its depth, where the light comes in, how much of the sky it throws back, and how much of it is a white break.
    sides = [((.13, .17, .155), (.62, .70, .665), .30, 0), ((.16, .27, .225), (.60, .79, .710), .26, 0), ((.30, .35, .330), (.86, .92, .895), .30, 0),
             ((.74, .81, .780), (.97, 1.0, .985), .00, 1), ((.36, .48, .435), (.88, .97, .930), .24, 0), ((.11, .18, .150), (.46, .61, .545), .30, 0),
             ((.70, .78, .750), (.98, 1.0, .990), .85, 0), ((.46, .53, .505), (.95, 1.0, .980), .18, 0)]
    for k, (deep, light, mirror, broken) in enumerate(sides):
        soft, way = tile_noise(rng, x.shape, (5, 5), 3), rng.random() * 6.283
        lit = .5 + .95 * ((a - .5) * np.cos(way) + (b - .5) * np.sin(way)) + .10 * soft
        for _ in range(3):                                                                     # other faces of it, seen through this one
            turn, where = rng.random() * 6.283, .18 * rng.standard_normal()
            lit = lit + np.where((a - .5) * np.cos(turn) + (b - .5) * np.sin(turn) > where, .26, -.12) * rng.random()
        lit = np.clip(lit, 0, 1)[..., None] ** 1.35
        c = np.array(deep) * (1 - lit) + np.array(light) * lit
        worn = np.zeros(x.shape)
        for q in (a, 1 - a, b, 1 - b):                                                         # its edges, each worn its own way
            worn = np.maximum(worn, np.clip((.02 + .075 * rng.random() ** 2 + .03 * soft - q) / .03, 0, 1) * (.45 + .5 * rng.random()))
        if broken:                                                                             # a rough face, rippled like a shell
            r = np.hypot(a - 1.2 * rng.random(), b + .3)
            c = c * (.955 + .045 * np.sin(2 * np.pi * r * 4 + 2 * soft))[..., None]
        c = c + (white - c) * worn[..., None]
        at = np.s_[(0 if k < 4 else n * 3 // 4):(n // 4 if k < 4 else n), k % 4 * n // 4:(k % 4 + 1) * n // 4]
        colour[at], metal[at], rough[at] = c, mirror * (1 - worn), .34 * np.maximum(worn, broken) + .06
    save(folder, 'crumb', 'a', np.clip(colour, 0, 1), keep)
    save(folder, 'crumb', 'm', metal, keep)
    save(folder, 'crumb', 'r', rough, keep)


def wire(folder, keep):
    """Wire net: squares of half an inch, welded; 4 x 4 of them, 2 units a repeat... the wire bends a little."""
    n = 256
    rng = np.random.Generator(np.random.PCG64(88))
    y, x = np.mgrid[0:n, 0:n] / n
    bx = tile_noise(rng, (n, n), (4, 2)) * .006; by = tile_noise(rng, (n, n), (2, 4)) * .006
    dx = np.abs(((x + bx) * 4) % 1 - .5) * 2; dy = np.abs(((y + by) * 4) % 1 - .5) * 2
    near = np.maximum(dx, dy)
    a = np.clip((near - .915) * n / 8 + .5, 0, 1)
    save(folder, 'wire', 'a', np.dstack([np.full((n, n), .55)] * 3 + [a]), keep, CUT)


def frost(folder, keep):
    """Etched glass: a white veil of fine grain, 32 units a repeat; a little more light goes straight through where it is thin."""
    n, rng = 512, np.random.Generator(np.random.PCG64(77))
    grain = ndimage.gaussian_filter(rng.standard_normal((n, n)), 1.1, mode='wrap')
    a = np.clip(.72 + .05 * tile_noise(rng, (n, n), (5, 5), 3) + .05 * grain / grain.std(), .5, .92)
    save(folder, 'frost', 'a', np.dstack([np.full((n, n), .84), np.full((n, n), .90), np.full((n, n), .88), a]), keep)


RAIN = (8, 8, 256, 12)  # columns, rows, texels a picture, pictures a second: five and a third seconds that begin again


def rain_heights():
    """Water on a window in the rain, 16 units a repeat: beads that stand, and a few drops that grow heavy, run, stop and run on,
    take what is in their way with them and leave a string of small beads. Yields the height of the water, in texels."""
    cols, rows, n, _ = RAIN
    frames = cols * rows
    rng = np.random.Generator(np.random.PCG64(404))
    y, x = np.mgrid[0:n, 0:n] + .5
    wrap = lambda d: (d + n / 2) % n - n / 2

    def cap(h, cx, cy, r, tall, long=1.0):  # a drop: a flat dome, longer above than below when it runs
        dx, dy = wrap(x - cx), wrap(y - cy)
        dy = np.where(dy < 0, dy / long, dy)
        np.maximum(h, tall * np.sqrt(np.clip(1 - (dx * dx + dy * dy) / (r * r), 0, None)), out=h)

    beads = []
    while len(beads) < 330:
        r = 1.3 + 3.4 * rng.random() ** 3
        cx, cy = rng.random(2) * n
        if all(np.hypot(wrap(cx - b[0]), wrap(cy - b[1])) > (r + b[2]) * .95 for b in beads):
            beads.append((cx, cy, r))
    runners = []
    for k in range(6):
        turns = 1 + k % 2
        phase = rng.random() * 2 * np.pi
        wander = [(rng.random() * 7 + 2, i, rng.random() * 2 * np.pi) for i in (1, 2, 3)]
        runners.append((rng.random() * n, rng.random() * n, turns, phase, wander, 4.2 + 2.2 * rng.random(), rng.integers(1, 4)))

    def place(runner, t):  # t in loops; it goes down (y grows), by fits and starts, and comes back to where it began
        x0, y0, turns, phase, wander, r, fits = runner
        s = t + .85 / (2 * np.pi * fits) * np.sin(2 * np.pi * fits * t + phase)
        cy = y0 + turns * n * s
        return x0 + sum(a * np.sin(2 * np.pi * i * cy / n + p) for a, i, p in wander), cy, r

    for f in range(frames):
        t = f / frames
        h = np.zeros((n, n))
        gone = np.zeros(len(beads))
        for runner in runners:
            # The way it has come in the last two fifths of the loop: a wet string that breaks into beads and dries.
            for k in range(46):
                back = k / 46 * .4
                cx, cy, r = place(runner, t - back)
                for i, b in enumerate(beads):
                    if np.hypot(wrap(cx - b[0]), wrap(cy - b[1])) < r + b[2] * .5:
                        gone[i] = max(gone[i], 1 - back / .4)
                if k % 3 == 1 and k > 3:
                    q = r * (.42 - .28 * back / .4) * (.7 + .6 * ((k * 7919) % 13) / 13)
                    cap(h, cx, cy, q, q * .5)
            cx, cy, r = place(runner, t)
            ahead = place(runner, t + .5 / frames)[1] - place(runner, t - .5 / frames)[1]
            cap(h, cx, cy, r, r * .62, 1.15 + min(1.3, ahead * .22))
        for (cx, cy, r), g in zip(beads, gone):
            q = r * np.sqrt(np.clip(1 - g * 1.15, 0, 1))
            if q > .9:
                cap(h, cx, cy, q, q * .55)
        yield ndimage.gaussian_filter(h, .55, mode='wrap')


def rain(folder, keep):
    cols, rows, n, _ = RAIN
    gx, gy = np.zeros((rows * n, cols * n)), np.zeros((rows * n, cols * n))
    for f, h in enumerate(rain_heights()):
        oy, ox = f // cols * n, f % cols * n
        gx[oy:oy + n, ox:ox + n] = (np.roll(h, -1, 1) - np.roll(h, 1, 1)) / 2
        gy[oy:oy + n, ox:ox + n] = (np.roll(h, -1, 0) - np.roll(h, 1, 0)) / 2
    limit = 1.1
    length = np.maximum(1, np.hypot(gx, gy) / limit)
    save(folder, 'rain', 'n', from_slope(gx / length, gy / length), keep)


def flat(folder, keep):
    """One colour each: a material without a picture would take the tag's own dark noise for its colour."""
    for name, colour in (('mirror', (.93, .98, .96)),):
        save(folder, name, 'a', np.broadcast_to(np.array(colour), (8, 8, 3)), keep)


PICTURES = {f.__name__: f for f in (wave, crack, crush, craze, pile, edge, crumb, wire, frost, rain, flat)}


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--out', type=Path, required=True)
    parser.add_argument('--only', nargs='*', choices=list(PICTURES), default=list(PICTURES))
    parser.add_argument('--png', action='store_true', help='keep the pictures beside the .dds files')
    args = parser.parse_args(argv)
    args.out.mkdir(parents=True, exist_ok=True)
    for name in args.only:
        PICTURES[name](args.out, args.png)
    return 0


if __name__ == '__main__':
    sys.exit(main())
