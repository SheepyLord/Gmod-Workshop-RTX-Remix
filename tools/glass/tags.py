"""The glass add-on's tag textures: 16x16 VTFs whose only job is a Remix hash, which the glass part's Remix mod replaces.

A tag's pixels come from SHA-256 of its name, so any machine and any Python makes the same file. One texture is no tag but
drawn as it is: `dust`, the puff of a break, an ordinary soft sprite that the renderer lights. Every file carries
TEXTUREFLAGS_NOLOD, or Texture Detail below High would load it without its top mip and change its hash (ADR 0426).

    python tools/glass/tags.py [--out <folder>]     writes <name>.vtf for every tag and prints the hashes
    python tools/glass/tags.py --native <file>      writes the slots' hashes for the native module (glass/native/optic_tags.inl)
"""
from __future__ import annotations

import argparse
import hashlib
import struct
import sys
from pathlib import Path

import numpy as np

SIZE, NOLOD, EIGHTBITALPHA, BGRA8888 = 16, 0x200, 0x2000, 12
# name: what is drawn with it. Order means nothing; a name must never change (its pixels, and so its hash, come from it).
TAGS = {
    'clear': 'window glass: panes, shards (a closed body)',
    'edge': 'broken faces of a shard or of a hole',
    'crack': 'the cracks of a pane and the stars round its impacts, laid on its faces',
    'crush': 'glass crushed to white grains: the heart of an impact',
    'craze': 'the web of tempered glass that has let go and still stands',
    'crumb': 'crumbs in flight and on the floor',
    'pile': 'dice and splinters heaped on a floor',
    'green': 'window glass, tinted green',
    'bronze': 'window glass, tinted bronze',
    'grey': 'window glass, tinted grey',
    'blue': 'window glass, tinted blue',
    'frost': 'frosted glass',
    'rain': 'window glass that rain runs down on',
    'wire': 'the wire net inside wired glass',
    'lying': 'window glass that lies on a floor: one thin sheet a shard',
    'lying_green': 'the same, tinted green',
    'lying_bronze': 'the same, tinted bronze',
    'lying_grey': 'the same, tinted grey',
    'lying_blue': 'the same, tinted blue',
}
# The slots of the tool "Glass & Optics" (nlglass/optics.lua): no material stands behind them; the client tells the renderer what each means at the moment.
SLOTS = [f'optic/{i:02}' for i in range(96)]
P1, P2, P3, P4, P5 = (0x9E3779B185EBCA87, 0xC2B2AE3D27D4EB4F, 0x165667B19E3779F9, 0x85EBCA77C2B2AE63, 0x27D4EB2F165667C5)
M64 = 0xFFFFFFFFFFFFFFFF


def xxh64(data: bytes) -> int:
    """XXH64 with seed 0 of a block of whole 32-byte stripes, as the runtime hashes a texture's top mip."""
    rotl = lambda x, r: ((x << r) | (x >> (64 - r))) & M64
    turn = lambda acc, lane: rotl((acc + lane * P2) & M64, 31) * P1 & M64
    assert len(data) >= 32 and len(data) % 32 == 0
    v = [(P1 + P2) & M64, P2, 0, -P1 & M64]
    for i, lane in enumerate(struct.unpack('<%dQ' % (len(data) // 8), data)):
        v[i % 4] = turn(v[i % 4], lane)
    h = (rotl(v[0], 1) + rotl(v[1], 7) + rotl(v[2], 12) + rotl(v[3], 18)) & M64
    for lane in v:
        h = ((h ^ turn(0, lane)) * P1 + P4) & M64
    h = (h + len(data)) & M64
    h = (h ^ h >> 33) * P2 & M64
    h = (h ^ h >> 29) * P3 & M64
    return h ^ h >> 32


def pixels(name: str) -> np.ndarray:
    """Dark noise, opaque: what a player would see for a moment if the mod were missing."""
    data = b''.join(hashlib.sha256(f'nlglass/{name}/{i}'.encode()).digest() for i in range(SIZE * SIZE * 3 // 32))
    grey = np.frombuffer(data, np.uint8).reshape(SIZE, SIZE, 3) // 6
    return np.dstack([grey, np.full((SIZE, SIZE), 255, np.uint8)])


def dust() -> np.ndarray:
    """A small cloud, white, its shape in the alpha: torn wisps, thin in most places, nothing at all well inside the edge."""
    n = 128
    y, x = (np.mgrid[0:n, 0:n] + .5) / n * 2 - 1

    def cloud(name, sizes, px, py):
        noise = np.zeros((n, n))
        for cells, weight in sizes:
            data = b''.join(hashlib.sha256(f'nlglass/{name}/{cells}/{i}'.encode()).digest() for i in range(cells * cells // 32 + 1))
            grid = np.frombuffer(data, np.uint8)[:cells * cells].reshape(cells, cells) / 255
            u, v = (px + 1) / 2 * cells - .5, (py + 1) / 2 * cells - .5
            i, j = np.floor(v).astype(int), np.floor(u).astype(int)
            s, t = v - i, u - j
            s, t = s * s * (3 - 2 * s), t * t * (3 - 2 * t)
            at = lambda a, b: grid[a % cells, b % cells]
            noise += weight * ((at(i, j) * (1 - t) + at(i, j + 1) * t) * (1 - s) + (at(i + 1, j) * (1 - t) + at(i + 1, j + 1) * t) * s)
        return noise

    # The place itself is pushed about by one noise before the other is read: that draws it out into wisps.
    dx, dy = cloud('push', ((5, .6), (10, .4)), x, y) - .5, cloud('pull', ((5, .6), (10, .4)), x, y) - .5
    noise = cloud('dust', ((5, .40), (10, .28), (20, .20), (40, .12)), x + .42 * dx, y + .42 * dy)
    r = np.hypot(x + .55 * dx, y + .55 * dy)
    dome = np.clip((.80 - r) / .80, 0, 1)
    a = np.clip((noise - .20) * 1.9, 0, 1) * dome ** .9 * np.clip((.94 - np.hypot(x, y)) * 5, 0, 1)
    for _ in range(8):  # no creases
        a = (a * 2 + np.roll(a, 1, 0) + np.roll(a, -1, 0)) / 4
        a = (a * 2 + np.roll(a, 1, 1) + np.roll(a, -1, 1)) / 4
    a = np.round(a / a.max() * .8, 6) * (np.hypot(x, y) < .97)
    return np.dstack([np.full((n, n, 3), 255, np.uint8), (a * 255 + .5).astype(np.uint8)])


def texture_hash(name: str) -> str:
    return '%016X' % xxh64((dust() if name == 'dust' else pixels(name)).tobytes())


def vtf(name: str) -> bytes:
    mips = [dust() if name == 'dust' else pixels(name)]
    size = mips[0].shape[0]
    while mips[-1].shape[0] > 1:
        a = mips[-1].astype(np.uint32)
        mips.append(((a[::2, ::2] + a[1::2, ::2] + a[::2, 1::2] + a[1::2, 1::2] + 2) // 4).astype(np.uint8))
    header = struct.pack('<4sIIIHHIHH4x3f4xf iBiBBH', b'VTF\0', 7, 2, 80, size, size, NOLOD | EIGHTBITALPHA, 1, 0,
                         .1, .1, .1, 1.0, BGRA8888, len(mips), -1, 0, 0, 1)
    return header.ljust(80, b'\0') + b''.join(m.tobytes() for m in reversed(mips))


def native() -> str:
    rows = [', '.join(f'0x{texture_hash(name)}ull' for name in SLOTS[i:i + 4]) for i in range(0, len(SLOTS), 4)]
    return '// Written by tools/glass/tags.py --native: the hash of each slot\'s texture (nlglass/optic/00 to 95), as the renderer has it.\n' + ',\n'.join(rows) + '\n'


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument('--out', type=Path, help='where the .vtf files go; without it only the hashes are printed')
    parser.add_argument('--native', type=Path, help='the file for the native module; nothing else is written then')
    args = parser.parse_args(argv)
    if args.native:
        args.native.write_text(native(), encoding='utf-8', newline='\n')
        return 0
    for name, what in [*TAGS.items(), *((name, 'a slot of Glass & Optics') for name in SLOTS)]:
        if args.out:
            file = args.out / f'{name}.vtf'
            file.parent.mkdir(parents=True, exist_ok=True)
            file.write_bytes(vtf(name))
        print(f'{texture_hash(name)}  nlglass/{name:8}  {what}')
    if args.out:
        (args.out / 'dust.vtf').write_bytes(vtf('dust'))
    return 0


if __name__ == '__main__':
    sys.exit(main())
