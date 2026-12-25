"""RTX Water's look data against water's physics (ADR 0397).

RTX Water keeps each water type's material twice: in its Lua data (cl_data.lua), which the native core gives the
Remix API, and in its Remix mod layer (materials.usda), which the map's own water faces and Lua's meshes get through
their tag textures. The two must say the same. No water type may be clearer than pure water, and no wave pattern's
normal layers may scroll slower than the slowest wave water has (capillary-gravity waves, about 0.23 m/s).
"""
from __future__ import annotations

import math
import re
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
ADDON = ROOT / 'packages' / 'fixes' / 'garrysmod' / 'garrysmod' / 'addons' / 'rtx_water'
DATA = ADDON / 'lua' / 'rtx_water' / 'cl_data.lua'
USDA = ROOT / 'packages' / 'fixes' / 'garrysmod' / 'rtx-remix' / 'mods' / 'rtx_water' / 'materials.usda'

METRES_PER_UNIT = 0.01905
# Pure water's absorption, 1/m, at 650, 550 and 450 nm (Pope and Fry 1997; Smith and Baker 1981 for 650 nm).
PURE_WATER = (0.34, 0.0565, 0.0092)
G, SIGMA, RHO = 9.81, 0.0728, 1000.0


def slowest_wave_units_per_second() -> float:
    """The minimum phase speed of capillary-gravity waves on water, (4 g sigma / rho) ** 0.25, in units a second."""
    return (4 * G * SIGMA / RHO) ** 0.25 / METRES_PER_UNIT


def srgb_to_linear(c: float) -> float:
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def block(text: str, name: str, start: int = 0) -> tuple[str, int]:
    """The body of `name = { ... }` (balanced braces) found from start, and the index after it."""
    m = re.compile(r'\b%s\s*=\s*\{' % re.escape(name)).search(text, start)
    if not m:
        raise AssertionError('no table %s' % name)
    depth, i = 0, m.end() - 1
    while True:
        if text[i] == '{':
            depth += 1
        elif text[i] == '}':
            depth -= 1
            if depth == 0:
                return text[m.end():i], i + 1
        i += 1


def numbers(text: str) -> list[float]:
    return [float(x) for x in re.findall(r'-?\d+(?:\.\d+)?', text)]


def read_data() -> dict:
    text = DATA.read_text(encoding='utf-8')
    types_body, _ = block(text, 'types')
    waves_body, _ = block(text, 'waves')
    order, _ = block(text, 'order')
    type_ids = re.findall(r'"(\w+)"', block(order, 'types')[0])
    wave_ids = re.findall(r'"(\w+)"', block(order, 'waves')[0])
    types = {}
    for tid in type_ids:
        body, _ = block(types_body, tid)
        material, _ = block(body, 'material')
        tags_body, _ = block(body, 'tags')
        tags = {}
        for wid in wave_ids:
            tag, _ = block(tags_body, wid)
            tags[wid] = re.search(r'hash\s*=\s*"0x([0-9A-F]{16})"', tag).group(1)
        types[tid] = {
            'color': tuple(numbers(block(material, 'color')[0])),
            'distance': float(re.search(r'\bdistance\s*=\s*([\d.]+)', material).group(1)),
            'ior': float(re.search(r'\bior\s*=\s*([\d.]+)', material).group(1)),
            'tags': tags,
        }
    waves = {}
    for wid in wave_ids:
        body, _ = block(waves_body, wid)
        wave = {}
        texture = re.search(r'texture\s*=\s*"([^"]+)"', body)
        if texture:
            motion, _ = block(body, 'motion')
            m = numbers(motion)
            wave = {
                'texture': texture.group(1).rsplit('/', 1)[-1],
                'repeat': float(re.search(r'repeatUnits\s*=\s*([\d.]+)', body).group(1)),
                'motion': ((m[0], m[1]), (m[2], m[3])),
            }
        waves[wid] = wave
    return {'types': types, 'waves': waves}


def read_usda() -> dict:
    text = USDA.read_text(encoding='utf-8')
    out = {}
    for m in re.finditer(r'over "mat_([0-9A-F]{16})"\s*\{(.*?)\n        \}', text, re.S):
        body = m.group(2)
        if 'AperturePBR_Opacity' in body:  # white water, bubbles, wet marks: read_spray
            continue
        normal = re.search(r'normalmap_texture\s*=\s*@\./textures/([^@]+)@', body)
        out[m.group(1)] = {
            'color': tuple(numbers(re.search(r'transmittance_color\s*=\s*\(([^)]*)\)', body).group(1))),
            'distance': float(re.search(r'transmittance_measurement_distance\s*=\s*([\d.]+)', body).group(1)),
            'ior': float(re.search(r'ior_constant\s*=\s*([\d.]+)', body).group(1)),
            'normal': normal.group(1) if normal else None,
        }
    return out


def read_spray() -> dict:
    """The solid materials of the mod layer: white water, bubbles under water and wet marks, by their pictures' names."""
    text = USDA.read_text(encoding='utf-8')
    out = {}
    for name, hash_ in re.findall(r'texture = "rtx_water/(\w+)",\s*hash = "0x([0-9A-F]{16})"', block(DATA.read_text(encoding='utf-8'), 'spray')[0]):
        found = re.search(r'over "mat_%s"\s*\{(.*?)\n        \}' % hash_, text, re.S)
        out[name] = found.group(1) if found else None
    return out


class RtxWaterLook(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.data = read_data()
        cls.usda = read_usda()

    def test_the_lua_data_and_the_mod_layer_say_the_same(self):
        seen = 0
        for tid, t in self.data['types'].items():
            for wid, hash_ in t['tags'].items():
                with self.subTest(type=tid, waves=wid):
                    self.assertIn(hash_, self.usda, 'materials.usda has no material for the tag')
                    m = self.usda[hash_]
                    self.assertEqual(m['color'], t['color'])
                    self.assertEqual(m['distance'], t['distance'])
                    self.assertEqual(m['ior'], t['ior'])
                    self.assertEqual(m['normal'], self.data['waves'][wid].get('texture'))
                    seen += 1
        self.assertEqual(seen, 18)

    def test_white_water_is_white_and_cut_where_its_pictures_were_made_for(self):
        spray = read_spray()
        self.assertEqual(set(spray), {'w_spray', 'w_air', 'w_mist', 'w_wet'})
        self.assertIsNone(spray.pop('w_mist'), 'the mist is drawn as it is')
        tool = (ROOT / 'tools' / 'water_textures.py').read_text(encoding='utf-8')
        reference = re.search(r'^REFERENCE = (\d+) / 255', tool, re.M).group(1)
        for name, body in spray.items():
            with self.subTest(material=name):
                self.assertIn('AperturePBR_Opacity', body)
                for texture in re.findall(r'@\./textures/([^@]+)@', body):
                    self.assertIn("'%s'" % texture, tool, 'the tool makes the texture')
                if name != 'w_wet':
                    self.assertIn('alpha_test_reference_value = ' + reference, body)
                    self.assertIn('bool inputs:blend_enabled = 0', body)
                # Light goes through many layers of spray: a tint of a few percent turned a whole splash turquoise.
                for colour in re.findall(r'color3f inputs:\w+ = \(([^)]*)\)', body):
                    c = numbers(colour)
                    self.assertLessEqual(max(c) - min(c), 0.02)

    def test_the_sun_behind_a_splash_comes_through_it(self):
        """The renderer's direct light through a thin film (Hanrahan and Krueger's single scattering in utility/brdf.slangh), the film across the
        line of sight and the sun 20 degrees beside it: at least as much as through a white sheet that passes half of it. With a measurement
        distance of 0.04 units it was a thousandth, and spray against a low sun looked like mud."""
        body = read_spray()['w_spray']
        value = lambda name: numbers(re.search(r'inputs:subsurface_%s = \(?([^)\n]*)' % name, body).group(1))
        distance, anisotropy = value('measurement_distance')[0], value('volumetric_anisotropy')[0]
        off = math.cos(math.radians(20))
        for passed, scattered in zip(value('transmittance_color'), value('single_scattering_albedo')):
            depth = -math.log(passed) / distance * distance ** 2
            phase = (1 - anisotropy ** 2) / (4 * math.pi * (1 + anisotropy ** 2 - 2 * anisotropy * off) ** 1.5)
            through = scattered * phase * (math.exp(-depth) - math.exp(-depth / off)) / (1 - off) * off
            self.assertGreater(through, 0.5 / math.pi * off)

    def test_no_water_type_is_clearer_than_pure_water(self):
        for tid, t in self.data['types'].items():
            metres = t['distance'] * METRES_PER_UNIT
            absorption = [-math.log(srgb_to_linear(c)) / metres for c in t['color']]
            for channel, a, pure in zip('rgb', absorption, PURE_WATER):
                with self.subTest(type=tid, channel=channel):
                    # 3 % below for rounding of the stored sRGB colour
                    self.assertGreaterEqual(a, pure * 0.97, '%s absorbs %.4f/m, pure water %.4f/m' % (tid, a, pure))

    def test_no_wave_layer_scrolls_slower_than_waters_slowest_wave(self):
        slowest = slowest_wave_units_per_second()
        self.assertAlmostEqual(slowest, 12.1, places=1)
        for wid, w in self.data['waves'].items():
            if not w:
                continue
            for layer, (u, v) in zip(('primary', 'secondary'), w['motion']):
                with self.subTest(waves=wid, layer=layer):
                    speed = math.hypot(u, v) * w['repeat']
                    self.assertGreaterEqual(speed, slowest, '%s %s layer: %.1f units/s' % (wid, layer, speed))


if __name__ == '__main__':
    unittest.main()
