"""Tag textures keep their Remix hash at every Texture Detail (ADR 0426).

RTX Water draws the water with tag textures: small textures whose only job is a Remix hash, which its Remix mod
replaces with a translucent water material, or which it registers as hidden for the map's own water faces. The
Poolrooms remaster does the same for its water, ceiling panels, void and caustics. Remix hashes a texture's top mip as
the game uploads it (XXH64, seed 0), and Garry's Mod's Texture Detail below High (mat_picmip 1 and 2) drops the top
mip of every texture without TEXTUREFLAGS_NOLOD: a 16x16 tag arrives as 8x8, its hash changes, nothing replaces or
hides it, and the water turns into the tag's grey noise (gm_poolrooms, 2026-12-18). The flag keeps a tag whole.
"""
from __future__ import annotations

import json
import lzma
import os
import re
import struct
import unittest
import zlib
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
FIXES = ROOT / 'packages' / 'fixes' / 'garrysmod'
ADDONS = FIXES / 'garrysmod' / 'addons'
WATER_TAGS = ADDONS / 'rtx_water' / 'materials' / 'rtx_water'
WATER_DATA = ADDONS / 'rtx_water' / 'lua' / 'rtx_water' / 'cl_data.lua'
WATER_MOD = FIXES / 'rtx-remix' / 'mods' / 'rtx_water' / 'materials.usda'
POOL_TAGS = ADDONS / 'gm_poolrooms_rtx' / 'materials' / 'poolrooms_rtx'
POOL_MOD = FIXES / 'rtx-remix' / 'mods' / 'gm_poolrooms_rtx' / 'materials.usda'

TEXTUREFLAGS_NOLOD = 0x200
IMAGE_FORMAT_BGRA8888 = 12
M64 = 0xFFFFFFFFFFFFFFFF
P1, P2, P3, P4, P5 = (0x9E3779B185EBCA87, 0xC2B2AE3D27D4EB4F, 0x165667B19E3779F9, 0x85EBCA77C2B2AE63,
                      0x27D4EB2F165667C5)


def _rotl(x: int, r: int) -> int:
    return ((x << r) | (x >> (64 - r))) & M64


def _round(acc: int, lane: int) -> int:
    return (_rotl((acc + lane * P2) & M64, 31) * P1) & M64


def xxh64(data: bytes, seed: int = 0) -> int:
    """XXH64, the hash the Remix runtime gives a texture's top mip (standard library only)."""
    n, i = len(data), 0
    if n >= 32:
        v = [(seed + P1 + P2) & M64, (seed + P2) & M64, seed & M64, (seed - P1) & M64]
        while i + 32 <= n:
            for k in range(4):
                v[k] = _round(v[k], struct.unpack_from('<Q', data, i + 8 * k)[0])
            i += 32
        h = (_rotl(v[0], 1) + _rotl(v[1], 7) + _rotl(v[2], 12) + _rotl(v[3], 18)) & M64
        for lane in v:
            h = ((h ^ _round(0, lane)) * P1 + P4) & M64
    else:
        h = (seed + P5) & M64
    h = (h + n) & M64
    while i + 8 <= n:
        h = (_rotl(h ^ _round(0, struct.unpack_from('<Q', data, i)[0]), 27) * P1 + P4) & M64
        i += 8
    if i + 4 <= n:
        h = (_rotl(h ^ (struct.unpack_from('<I', data, i)[0] * P1 & M64), 23) * P2 + P3) & M64
        i += 4
    while i < n:
        h = (_rotl(h ^ (data[i] * P5 & M64), 11) * P1) & M64
        i += 1
    h ^= h >> 33
    h = h * P2 & M64
    h ^= h >> 29
    h = h * P3 & M64
    return h ^ (h >> 32)


def tag_bytes(path: Path) -> bytes:
    """Allow a pointer-only developer checkout. Actions must have pulled the actual test inputs."""
    data = path.read_bytes()
    if data.startswith(b'version https://git-lfs.github.com/spec/v1'):
        if os.environ.get('GITHUB_ACTIONS') == 'true':
            raise AssertionError(f'CI did not fetch {path.name} from Git LFS')
        index = json.loads((FIXES.parent / 'files.json').read_bytes())['files']
        entry = index[path.with_suffix('').relative_to(FIXES.parent).as_posix()]
        if data.decode('ascii').splitlines()[1:] != ['oid sha256:' + entry['stored_sha256'], 'size ' + str(entry['stored_size'])]:
            raise AssertionError(f'{path.name} does not match the package index')
        raise unittest.SkipTest('tag textures are Git LFS pointers in this checkout')
    return lzma.decompress(data)


def read_tag(path: Path) -> dict:
    """A stored tag VTF: its header fields and its mips, largest first (7.2 layout, one frame, no low-res image)."""
    data = tag_bytes(path)
    if data[:4] != b'VTF\0':
        raise AssertionError(f'{path.name}: not a VTF')
    major, minor, header = struct.unpack_from('<III', data, 4)
    width, height, flags, frames = struct.unpack_from('<HHIH', data, 16)
    image_format = struct.unpack_from('<i', data, 52)[0]
    mip_count = data[56]
    low_format = struct.unpack_from('<i', data, 57)[0]
    if (major, minor, header, frames, image_format, low_format) != (7, 2, 80, 1, IMAGE_FORMAT_BGRA8888, -1):
        raise AssertionError(f'{path.name}: not the BGRA8888 7.2 layout the tags use')
    sizes = [(max(1, width >> m), max(1, height >> m)) for m in range(mip_count)]
    mips, offset = {}, header
    for w, h in reversed(sizes):  # stored smallest first
        mips[(w, h)] = data[offset:offset + w * h * 4]
        offset += w * h * 4
    if offset != len(data):
        raise AssertionError(f'{path.name}: {len(data) - offset} bytes after the mips')
    return {'width': width, 'height': height, 'flags': flags, 'mips': mips}


def top_hash(tag: dict) -> str:
    return '%016X' % xxh64(tag['mips'][(tag['width'], tag['height'])])


def mod_materials(usda: Path) -> set[str]:
    return {h.upper() for h in re.findall(r'over "mat_([0-9A-Fa-f]{16})"', usda.read_text(encoding='utf-8'))}


class Xxh64Tests(unittest.TestCase):
    def test_reference_values(self):
        # The reference implementation's results (xxhash 3), also for inputs past one 32-byte stripe.
        self.assertEqual(xxh64(b''), 0xEF46DB3751D8E999)
        self.assertEqual(xxh64(b'a'), 0xD24EC4F1A98C6E5B)
        self.assertEqual(xxh64(b'abc'), 0x44BC2CF5AD770999)
        self.assertEqual(xxh64(bytes(range(256)) * 3), 0x8E03C838C596036F)


class TagTextureTests(unittest.TestCase):
    def tags(self, folder: Path) -> dict[str, dict]:
        found = {p.name[:-len('.vtf.xz')]: read_tag(p) for p in sorted(folder.glob('*.vtf.xz'))}
        self.assertTrue(found, f'no tags in {folder}')
        return found

    def test_every_tag_ignores_texture_detail(self):
        """TEXTUREFLAGS_NOLOD: mat_picmip never drops a tag's top mip, so its hash stays (ADR 0426)."""
        for folder in (WATER_TAGS, POOL_TAGS):
            for name, tag in self.tags(folder).items():
                with self.subTest(tag=f'{folder.name}/{name}'):
                    self.assertTrue(tag['flags'] & TEXTUREFLAGS_NOLOD,
                                    'without NOLOD, Texture Detail Medium or Low halves it and Remix loses its hash')

    def test_rtx_water_tags_hash_to_their_data(self):
        """Each tag's top mip hashes to the hash cl_data.lua registers, and each water type's tag has its material."""
        listed = dict(re.findall(r'texture = "rtx_water/(\w+)",\s*hash = "0x([0-9A-F]{16})"',
                                 WATER_DATA.read_text(encoding='utf-8')))
        tags = self.tags(WATER_TAGS)
        self.assertEqual(set(listed), set(tags), 'cl_data.lua and the tag folder name the same tags')
        materials = mod_materials(WATER_MOD)
        for name, tag in tags.items():
            with self.subTest(tag=name):
                self.assertEqual(top_hash(tag), listed[name])
                if name not in ('hidden', 'w_mist'):  # a category, no material: hidden, and drawn as it is
                    self.assertIn(listed[name], materials)

    def test_rtx_water_tags_carry_their_files_crc(self):
        """RTX Water's self-check (GitHub issue 46) reads each tag file as the game loads it and compares its CRC-32 with
        the one cl_data.lua records: a tag regenerated or flagged again needs its CRC written too."""
        listed = {name: int(crc) for name, crc in re.findall(
            r'texture = "rtx_water/(\w+)",\s*hash = "0x[0-9A-F]{16}",\s*crc = (\d+),', WATER_DATA.read_text(encoding='utf-8'))}
        stored = {p.name[:-len('.vtf.xz')]: zlib.crc32(tag_bytes(p))
                  for p in sorted(WATER_TAGS.glob('*.vtf.xz'))}
        self.assertEqual(listed, stored)

    def test_a_halved_tag_has_another_hash(self):
        """Why the flag matters: the mip a lower Texture Detail would upload hashes differently (the PoC saw the hide
        tag's 8x8 hash, 0x2940A0EDAC0FB2DC, on gm_poolrooms' water at mat_picmip 1)."""
        hidden = self.tags(WATER_TAGS)['hidden']
        self.assertEqual('%016X' % xxh64(hidden['mips'][(8, 8)]), '2940A0EDAC0FB2DC')
        self.assertNotEqual('%016X' % xxh64(hidden['mips'][(8, 8)]), top_hash(hidden))

    def test_poolrooms_tags_hash_to_their_materials(self):
        """Each of the remaster's tags is a material of its mod layer, and its water tag is the hash its Lua names."""
        materials = mod_materials(POOL_MOD)
        tags = self.tags(POOL_TAGS)
        for name, tag in tags.items():
            with self.subTest(tag=name):
                self.assertIn(top_hash(tag), materials)
        lua = (ADDONS / 'gm_poolrooms_rtx' / 'lua' / 'poolrooms_rtx' / 'cl_main.lua').read_text(encoding='utf-8')
        self.assertIn('local WATER_TAG_HASH = "0x%s"' % top_hash(tags['water_tag']), lua)


if __name__ == '__main__':
    unittest.main()
