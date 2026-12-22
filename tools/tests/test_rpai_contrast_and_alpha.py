"""Offline tests of rpai's additions of 2026-12-01 to 2026-12-07, made in the user's installed copy of the skill and
copied here on 2026-12-11: each class its own level over a game's roughness (rough_level, rough_gain, rough_min), a
game's fine print as relief and sheen (a texture's pattern_map; pattern, pattern_rough), metallic kept sharp at
class borders (rpai 0.1.1), no albedo published for an f0 lift that changes nothing, region rules' "open": false,
a texture's alpha setting (usda.alpha_inputs, the model layer, publish), and scripts/wuwa_maps.py's shared variant
maps and channel-by-channel resize."""
import contextlib
import importlib.util
import io
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

REPO = Path(__file__).resolve().parents[2]
SKILL = REPO / 'skills' / 'mmd-remix-pbr'
sys.path.insert(0, str(SKILL / 'tool'))
from rpai import cli, config, dds, usda  # noqa: E402

NUMERIC = all(importlib.util.find_spec(name) for name in ('numpy', 'scipy', 'PIL'))  # rpai's requirements
if NUMERIC:
    import numpy as np
    from PIL import Image

    from rpai import compose, uvmask
    from rpai.classify import CLASS_ID


def load_script(name):
    spec = importlib.util.spec_from_file_location(name, SKILL / 'scripts' / f'{name}.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


HASH = '0123456789ABCDEF'
MAPS = {'albedo': '../textures/model/a.a.rtex.dds', 'roughness': '../textures/model/r.r.rtex.dds'}


class ScratchTests(unittest.TestCase):
    def setUp(self):
        scratch = REPO / 'out' / 'tmp'
        scratch.mkdir(parents=True, exist_ok=True)
        self.temp = tempfile.TemporaryDirectory(dir=scratch, prefix='rpai-contrast-')
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)


class AlphaSettingTests(ScratchTests):
    def test_the_names_are_the_runtimes_enum_values(self):
        # surface_shared.h: BlendType kAlpha 0 ... kReverseColor 10, AlphaTestType kNever 0 ... kAlways 7.
        self.assertEqual(sorted(usda.BLEND_TYPES.values()), list(range(11)))
        self.assertEqual(sorted(usda.ALPHA_TESTS.values()), list(range(8)))
        self.assertEqual([usda.BLEND_TYPES[n] for n in ('alpha', 'color', 'multiplicative', 'reverse_color')],
                         [0, 3, 7, 10])
        self.assertEqual([usda.ALPHA_TESTS[n] for n in ('never', 'greater', 'always')], [0, 4, 7])

    def test_blend_by_the_albedos_alpha(self):
        lines = usda.alpha_inputs({'blend': 'alpha', 'alpha_test': 'always'})
        self.assertEqual([line.strip() for line in lines],
                         ['bool inputs:use_legacy_alpha_state = 0', 'bool inputs:blend_enabled = 1',
                          'int inputs:blend_type = 0', 'int inputs:alpha_test_type = 7'])

    def test_blend_type_0_is_not_off(self):
        # 0 == False in Python: the alpha blend must not read as "no blending".
        self.assertIn('bool inputs:blend_enabled = 1', '\n'.join(usda.alpha_inputs({'blend': 0})))
        for off in ({}, {'blend': False}, {'blend': None}):
            with self.subTest(off=off):
                text = '\n'.join(usda.alpha_inputs(off))
                self.assertIn('bool inputs:use_legacy_alpha_state = 0', text)
                self.assertIn('bool inputs:blend_enabled = 0', text)
                self.assertNotIn('blend_type', text)
                self.assertIn('int inputs:alpha_test_type = 7', text)  # the default test

    def test_an_alpha_test_with_its_reference(self):
        text = '\n'.join(usda.alpha_inputs({'alpha_test': 'greater', 'alpha_test_reference': 0.5}))
        self.assertIn('int inputs:alpha_test_type = 4', text)
        self.assertIn('float inputs:alpha_test_reference_value = 0.5', text)
        self.assertIn('int inputs:blend_type = 7', '\n'.join(usda.alpha_inputs({'blend': 7})))

    def test_bad_settings_raise_value_error(self):
        for bad in ({'blend': 'alpah'}, {'blend': 11}, {'blend': -1}, {'blend': True}, {'blend': 1.0},
                    {'alpha_test': 'sometimes'}, {'alpha_test': 8}, {'alpha_test': True}, {'alpha_test': 7.0},
                    {'alpha_test_reference': 1.5}, {'alpha_test_reference': -0.1}, True, 'alpha', ['alpha']):
            with self.subTest(bad=bad), self.assertRaises(ValueError):
                usda.alpha_inputs(bad)

    def test_the_material_takes_its_alpha_unless_it_scatters(self):
        plain = usda.material_block(HASH, MAPS, 0)
        self.assertNotIn('use_legacy_alpha_state', plain)
        self.assertEqual(usda.material_block(HASH, MAPS, 0, alpha=None), plain)
        sheer = usda.material_block(HASH, MAPS, 0, alpha={'blend': 'alpha'})
        self.assertIn('int inputs:blend_type = 0', sheer)
        # inside the shader, before its closing brace and the material's
        self.assertLess(sheer.index('int inputs:alpha_test_type = 7'), sheer.rindex('            }'))
        self.assertTrue(sheer.endswith('            }\n        }'))
        scattering = usda.material_block(HASH, MAPS, 0, 0.0, {'radius_scale': 0.4}, None, {'blend': 'alpha'})
        self.assertIn('bool inputs:subsurface_diffusion_profile = 1', scattering)
        self.assertEqual(scattering.count('use_legacy_alpha_state'), 1)  # the scattering's own, opaque
        self.assertIn('bool inputs:blend_enabled = 0', scattering)
        self.assertNotIn('blend_type', scattering)

    def test_the_layer_takes_six_field_tuples_and_the_old_ones(self):
        path = self.root / 'models' / 'model.usda'
        usda.write_model_layer(path, [(HASH, MAPS, 0), ('FEDCBA9876543210', MAPS, 0, None, None, {'blend': 'alpha'})],
                               0, 'test')
        text = path.read_text(encoding='utf-8')
        self.assertEqual(text.count('bool inputs:blend_enabled = 1'), 1)
        self.assertLess(text.index('mat_0123456789ABCDEF'), text.index('mat_FEDCBA9876543210'))
        self.assertGreater(text.index('blend_enabled'), text.index('mat_FEDCBA9876543210'))


class PublishAlphaTests(ScratchTests):
    def publish(self, generated, textures):
        settings = config.Settings(textures=textures)
        png = self.root / 'work' / 'map.png'
        png.parent.mkdir(parents=True)
        png.write_bytes(b'generated fixture; no image decoder needed')
        for info in generated.values():
            info['maps'] = {kind: str(png) for kind in info['maps']}
        hashes = {key: {'use': [f'{i:016X}']} for i, key in enumerate(generated, start=1)}
        ctx = SimpleNamespace(key='model', settings=settings, args=SimpleNamespace(no_prune=True),
                              asset=SimpleNamespace(asset_id='abc'),
                              read=lambda name: generated if name == 'generated.json' else {'textures': hashes},
                              mod_dir=lambda: self.root / 'mod')

        def encode(jobs, **kwargs):
            for source, dest, kind in jobs:
                dest.parent.mkdir(parents=True, exist_ok=True)
                dest.write_bytes(b'DDS fixture ' + kind.encode())

        out = io.StringIO()
        with patch.object(dds, 'encode', side_effect=encode) as encoder, contextlib.redirect_stdout(out):
            cli.cmd_publish(ctx)
        self.encoder = encoder
        return (self.root / 'mod' / 'models' / 'model.usda').read_text(encoding='utf-8'), out.getvalue()

    def test_publish_writes_a_sheets_alpha_by_its_file_name_or_key(self):
        generated = {
            'sheer': {'source': str(self.root / 'src' / '饰.png'), 'maps': {'albedo': ''}},
            'keyed': {'maps': {'albedo': ''}},  # a record without its source: looked up by the key
            'plain': {'source': str(self.root / 'src' / 'cloth.png'), 'maps': {'roughness': ''}},
            'skin': {'source': str(self.root / 'src' / 'body.png'), 'maps': {'albedo': ''},
                     'subsurface': {'radius_scale': 0.4, 'radius': None}},
        }
        textures = {'饰.png': {'alpha': {'blend': 'alpha', 'alpha_test': 'always'}},
                    'keyed': {'alpha': {'alpha_test': 'greater', 'alpha_test_reference': 0.5}},
                    'body.png': {'alpha': {'blend': 'alpha'}}}
        text, log = self.publish(generated, textures)
        self.assertEqual(text.count('int inputs:blend_type = 0'), 1)  # 饰.png only: body.png scatters
        self.assertEqual(text.count('float inputs:alpha_test_reference_value = 0.5'), 1)
        self.assertEqual(text.count('bool inputs:use_legacy_alpha_state = 0'), 3)  # 饰, keyed, the skin's own
        self.assertIn('body.png: alpha setting ignored', log)

    def test_publish_without_alpha_settings_writes_none(self):
        text, _ = self.publish({'plain': {'source': str(self.root / 'cloth.png'), 'maps': {'albedo': ''}}}, {})
        self.assertNotIn('use_legacy_alpha_state', text)

    def test_a_bad_alpha_stops_the_publish_before_anything_is_written(self):
        generated = {'a': {'source': str(self.root / 'a.png'), 'maps': {'albedo': ''}},
                     'b': {'source': str(self.root / 'b.png'), 'maps': {'albedo': ''}}}
        with self.assertRaises(ValueError):
            self.publish(generated, {'b.png': {'alpha': {'blend': 'alpah'}}})
        self.assertFalse((self.root / 'mod').exists())


@unittest.skipUnless(NUMERIC, 'needs numpy, scipy and Pillow (rpai requirements)')
class RegionOpenTests(unittest.TestCase):
    def test_open_false_keeps_a_one_texel_line(self):
        ids = np.full((32, 32), CLASS_ID['cloth'], np.uint8)
        rgba = np.full((32, 32, 4), 60, np.uint8)
        rgba[..., 3] = 255
        rgba[:, 15, :3] = (230, 190, 60)  # a gold pinstripe one texel wide on grey cloth
        rule = {'within': ['cloth'], 'class': 'metal', 'hue': [30, 60], 'sat': [0.4, 1.0], 'val': [0.5, 1.0]}
        self.assertFalse((uvmask.apply_regions(ids, rgba, [rule]) == CLASS_ID['metal']).any())  # opened away
        metal = uvmask.apply_regions(ids, rgba, [dict(rule, open=False)]) == CLASS_ID['metal']
        self.assertTrue(metal[:, 15].all())
        self.assertFalse(metal[:, :14].any() or metal[:, 17:].any())  # one dilation, as before


@unittest.skipUnless(NUMERIC, 'needs numpy, scipy and Pillow (rpai requirements)')
class ContrastTests(unittest.TestCase):
    SIZE = 64

    def raw(self, rough, pattern=None, albedo=128):
        normal = np.zeros((self.SIZE, self.SIZE, 3), np.float32)
        normal[..., 2] = 1
        rgba = np.full((self.SIZE, self.SIZE, 4), albedo, np.uint8)
        rgba[..., 3] = 255
        extra = {} if pattern is None else {'pattern': pattern}
        return compose.RawMaps(compose.Albedo(rgba, False, (self.SIZE, self.SIZE), False), normal,
                               rough.astype(np.float32), None, None, frozenset({'normal', 'roughness'}), **extra)

    def halves(self):
        """Cloth on the left half, metal on the right."""
        ids = np.full((self.SIZE, self.SIZE), CLASS_ID['cloth'], np.uint8)
        ids[:, self.SIZE // 2:] = CLASS_ID['metal']
        return ids

    def checker(self, base=0.4, spread=0.05):
        """A game's roughness: one level with a fine print of +-spread around it."""
        y, x = np.indices((self.SIZE, self.SIZE))
        return base + spread * np.where((x + y) % 2 == 0, 1.0, -1.0)

    def roughness(self, raw, ids, presets):
        maps, _ = compose.compose_maps(raw, ids, config.Settings(presets=presets))
        return maps['roughness'].astype(np.float32) / 255

    def assertLevels(self, rough, low, high, columns):
        values = rough[:, columns]
        self.assertAlmostEqual(float(values.min()), low, delta=0.006)
        self.assertAlmostEqual(float(values.max()), high, delta=0.006)

    def test_rough_level_and_gain_set_one_class_and_leave_the_others(self):
        raw, ids = self.raw(self.checker()), self.halves()
        cloth, metal = slice(0, 27), slice(37, 64)  # away from the class border's blur
        plain = self.roughness(raw, ids, {})
        self.assertLevels(plain, 0.35, 0.45, cloth)  # used as made
        level = self.roughness(raw, ids, {'cloth': {'rough_level': 0.7}})
        self.assertLevels(level, 0.65, 0.75, cloth)  # moved, the print kept around it
        np.testing.assert_array_equal(level[:, metal], plain[:, metal])
        self.assertLevels(self.roughness(raw, ids, {'cloth': {'rough_gain': 2.0}}), 0.30, 0.50, cloth)
        self.assertLevels(self.roughness(raw, ids, {'cloth': {'rough_level': 0.7, 'rough_gain': 0.5}}),
                          0.675, 0.725, cloth)

    def test_rough_min_is_a_floor_applied_last(self):
        raw, ids = self.raw(self.checker()), self.halves()
        self.assertLevels(self.roughness(raw, ids, {'cloth': {'rough_min': 0.42}}), 0.42, 0.45, slice(0, 27))
        # after a gain that would reach 0.2
        self.assertLevels(self.roughness(raw, ids, {'cloth': {'rough_gain': 4.0, 'rough_min': 0.3}}),
                          0.3, 0.6, slice(0, 27))

    def pattern(self):
        height = np.zeros((self.SIZE, self.SIZE), np.float32)
        height[8:20, 8:20] = 1.0  # a raised square of print on the cloth half
        return height

    def test_a_pattern_is_raised_and_glossier_only_where_it_is(self):
        ids = self.halves()
        with_print = self.raw(np.full((self.SIZE, self.SIZE), 0.6), self.pattern())
        plain, _ = compose.compose_maps(with_print, ids, config.Settings())
        without, _ = compose.compose_maps(self.raw(np.full((self.SIZE, self.SIZE), 0.6)), ids, config.Settings())
        for kind in ('normal', 'roughness', 'metallic'):  # a pattern map without the class keys changes nothing
            np.testing.assert_array_equal(plain[kind], without[kind])
        raised, _ = compose.compose_maps(with_print, ids, config.Settings(presets={'cloth': {'pattern': 0.18}}))
        changed = (raised['normal'] != plain['normal']).any(axis=2)
        self.assertTrue(changed[6:22, 6:22].any())
        self.assertFalse(changed[30:, :].any() or changed[:, 28:].any())  # nothing away from the print
        rough = self.roughness(with_print, ids, {'cloth': {'pattern_rough': 0.1}})
        self.assertAlmostEqual(float(rough[12, 12]), 0.55, delta=0.006)  # h 1: 0.1 * 1 / 2 smoother
        self.assertAlmostEqual(float(rough[40, 12]), 0.60, delta=0.006)

    def test_pattern_slopes_take_their_median_where_the_pattern_is(self):
        slopes = compose.pattern_slopes(self.pattern())
        magnitude = np.hypot(slopes[..., 0], slopes[..., 1])
        self.assertAlmostEqual(float(np.median(magnitude[magnitude > 1e-3])), 1.0, places=4)
        np.testing.assert_array_equal(compose.pattern_slopes(np.zeros((8, 8), np.float32)), np.zeros((8, 8, 2)))

    def test_metal_lines_stay_metal(self):
        ids = np.full((self.SIZE, self.SIZE), CLASS_ID['cloth'], np.uint8)
        ids[:, 31:33] = CLASS_ID['metal']  # a two-texel gold line
        maps, _ = compose.compose_maps(self.raw(np.full((self.SIZE, self.SIZE), 0.5)), ids, config.Settings())
        metallic = maps['metallic'].astype(np.float32) / 255
        self.assertGreater(float(metallic[:, 31:33].min()), 0.85)  # blurred 1 texel it was 0.64
        self.assertEqual(float(metallic[:, :28].max()), 0.0)
        self.assertEqual(float(metallic[:, 36:].max()), 0.0)

    def test_an_f0_lift_that_changes_nothing_publishes_no_albedo(self):
        raw = self.raw(np.full((self.SIZE, self.SIZE), 0.5))
        cloth = np.full((self.SIZE, self.SIZE), CLASS_ID['cloth'], np.uint8)
        maps, _ = compose.compose_maps(raw, cloth, config.Settings(presets={'metal': {'f0': 0.74}}))
        self.assertNotIn('albedo', maps)  # no metal texel on the sheet: the game's texture stays the albedo
        maps, _ = compose.compose_maps(raw, self.halves(), config.Settings(presets={'metal': {'f0': 0.74}}))
        self.assertIn('albedo', maps)
        self.assertGreater(int(maps['albedo'][0, -1, 0]), 128)  # the metal half lifted
        self.assertEqual(int(maps['albedo'][0, 0, 0]), 128)


@unittest.skipUnless(NUMERIC, 'needs numpy, scipy and Pillow (rpai requirements)')
class PatternMapTests(ScratchTests):
    def test_a_pattern_map_is_read_as_128_plus_32_h(self):
        size = 16
        source = self.root / 'sheet.png'
        Image.fromarray(np.full((size, size, 4), 128, np.uint8), 'RGBA').save(source)
        normal = self.root / 'sheet_normal.png'
        Image.fromarray(np.full((size, size, 3), (128, 128, 255), np.uint8), 'RGB').save(normal)
        rough = self.root / 'sheet_rough.png'
        Image.fromarray(np.full((size, size), 140, np.uint8), 'L').save(rough)
        grey = np.full((size, size), 128, np.uint8)
        grey[:, :4], grey[:, 4:8] = 160, 96
        pattern = self.root / 'sheet_pattern.png'
        Image.fromarray(grey, 'L').save(pattern)
        raw = compose.load_or_make_raw(source, (size, size), config.Settings(max_size=size), None,
                                       self.root / 'cache', 'k', log=lambda *a: None,
                                       extra_authored={'normal': normal, 'roughness': rough, 'pattern': pattern},
                                       convention='DirectX')
        self.assertIn('pattern', raw.authored)
        self.assertAlmostEqual(float(raw.pattern[0, 0]), 1.0, places=4)
        self.assertAlmostEqual(float(raw.pattern[0, 5]), -1.0, places=4)
        self.assertAlmostEqual(float(raw.pattern[0, 10]), 0.0, places=4)


@unittest.skipUnless(NUMERIC, 'needs numpy, scipy and Pillow (rpai requirements)')
class WuwaMapsTests(ScratchTests):
    def setUp(self):
        super().setUp()
        self.wuwa = load_script('wuwa_maps')

    def png(self, name, colour=(120, 90, 60, 255), size=8):
        path = self.root / name
        Image.fromarray(np.full((size, size, 4), colour, np.uint8), 'RGBA').save(path)
        return path

    def test_colour_variants_share_their_parts_maps(self):
        for name in ('T_X_Up01_D.png', 'T_X_Up02_D.png', 'T_X_Up_Switch_D.png', 'T_X_Up_N.png', 'T_X_Up01_FTM.png',
                     'T_X_Hair01_D.png'):
            self.png(name)
        fams = self.wuwa.families(self.root)
        self.assertEqual(fams['t_x_up01']['n'].name, 'T_X_Up_N.png')
        self.assertEqual(fams['t_x_up01']['ftm'].name, 'T_X_Up01_FTM.png')  # its own wins
        self.assertEqual(fams['t_x_up02']['n'].name, 'T_X_Up_N.png')
        self.assertNotIn('ftm', fams['t_x_up02'])
        self.assertEqual(fams['t_x_up_switch']['n'].name, 'T_X_Up_N.png')
        self.assertNotIn('n', fams['t_x_hair01'])

    def test_maps_are_resized_channel_by_channel(self):
        # Pillow resizes RGBA premultiplied by alpha: where a game map's alpha (data, not coverage) is 0 its colour
        # would read as 0, and elsewhere be scaled by it.
        colour = np.full((4, 4, 4), (192, 160, 128, 0), np.uint8)
        colour[:, 2:, 3] = 51  # alpha 0.2 on the right half
        path = self.root / 'T_X_Up_N.png'
        Image.fromarray(colour, 'RGBA').save(path)
        rgba = self.wuwa.load_rgba(path, (8, 8))
        np.testing.assert_allclose(rgba[..., 0], 192 / 255, atol=1e-4)
        np.testing.assert_allclose(rgba[..., 2], 128 / 255, atol=1e-4)
        self.assertAlmostEqual(float(rgba[0, 0, 3]), 0.0, places=4)
        self.assertAlmostEqual(float(rgba[0, -1, 3]), 0.2, places=4)
        n = self.wuwa.load_n(path, (8, 8))
        np.testing.assert_allclose(n['normal'][..., 0], 192 / 255, atol=1e-4)  # not scaled by the roughness


if __name__ == '__main__':
    unittest.main()
