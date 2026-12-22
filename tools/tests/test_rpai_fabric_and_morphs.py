"""Offline tests of rpai's additions of 2026-12-01: outfits switched by UV morphs (pmx.read_uv_morphs,
pmx.with_uv_morphs, scripts/bake_morph.py), fabric detail over a game's maps (compose), the region rules'
mask image (2026-11-17), and texture signatures that stay the same for a sheet that uses none of them."""
import contextlib
import hashlib
import importlib.util
import io
import json
import os
import struct
import sys
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import patch

REPO = Path(__file__).resolve().parents[2]
SCRATCH = REPO / 'out' / 'tmp'  # AGENTS.md rule 9, whatever TEMP says
SCRATCH.mkdir(parents=True, exist_ok=True)
SKILL = REPO / 'skills' / 'mmd-remix-pbr'
sys.path.insert(0, str(SKILL / 'tool'))
from rpai import __version__, cli, config  # noqa: E402

NUMERIC = all(importlib.util.find_spec(name) for name in ('numpy', 'scipy', 'PIL'))  # rpai's requirements
if NUMERIC:
    import numpy as np
    from PIL import Image

    from rpai import compose, pmx, uvmask
    from rpai.classify import CLASS_ID, class_params


def load_script(name):
    spec = importlib.util.spec_from_file_location(name, SKILL / 'scripts' / f'{name}.py')
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module


bake_morph = load_script('bake_morph')  # standard library only

# A small model: index sizes for vertices, textures, materials, bones, morphs and rigid bodies.
VS, TS, MS, BS, MOS, RS = 2, 1, 1, 2, 1, 1
UV = [(0.1, 0.1), (0.4, 0.1), (0.1, 0.4), (0.4, 0.4), (0.25, 0.6), (0.45, 0.6)]
FACES = [(0, 1, 2), (2, 1, 3), (3, 4, 5)]  # material 0 has the first two triangles, material 1 the last
DIFFUSE = [(0.8, 0.6, 0.4, 1.0), (1.0, 1.0, 1.0, 1.0)]
UV_A = [(0, 0.5, 0.0), (1, 0.5, 0.0), (2, 0.5, 0.25)]  # the UV morph uvA: (vertex, du, dv)


def _text(value):
    data = value.encode('utf-16-le')
    return struct.pack('<i', len(data)) + data


def _morph(name, kind, entries):
    return _text(name) + _text(name) + bytes([4, kind]) + struct.pack('<i', len(entries)) + b''.join(entries)


def synthetic_pmx():
    """A PMX 2.1 in UTF-16 with one additional UV, every vertex deform kind, an IK bone with an inherited
    rotation, fixed and local axes and an external parent, and every morph kind the readers step over.

    Morphs: uvA (UV), vtx (vertex), mat (material: multiply on 0, add on 1), uv1 (additional UV), bone,
    grp (a group: uvA at 0.5 and the four others at 1), outer (grp at 0.5), self (a group holding itself
    and uvA), flip and impulse."""
    out = bytearray(b'PMX ' + struct.pack('<f', 2.1) + bytes([8, 0, 1, VS, TS, MS, BS, MOS, RS]))
    out += _text('模型') + _text('Model') + _text('') + _text('')
    deforms = [b'\x00' + struct.pack('<h', 0),
               b'\x01' + struct.pack('<hhf', 0, 1, 0.5),
               b'\x02' + struct.pack('<4h4f', 0, 1, 0, 1, 0.25, 0.25, 0.25, 0.25),
               b'\x03' + struct.pack('<hhf9f', 0, 1, 0.5, *[0.0] * 9),
               b'\x04' + struct.pack('<4h4f', 0, 1, 0, 1, 0.25, 0.25, 0.25, 0.25),
               b'\x00' + struct.pack('<h', 1)]
    out += struct.pack('<i', len(UV))
    for i, (uv, deform) in enumerate(zip(UV, deforms)):
        out += struct.pack('<3f3f2f4f', i, 2 * i, 3 * i, 0, 1, 0, *uv, 0, 0, 0, 0) + deform + struct.pack('<f', 1)
    out += struct.pack('<i', 3 * len(FACES)) + struct.pack(f'<{3 * len(FACES)}H', *[v for f in FACES for v in f])
    out += struct.pack('<i', 2) + _text('a.png') + _text('sub\\b.png')
    out += struct.pack('<i', 2)
    for index, (toon, count) in enumerate(((bytes([1, 3]), 6), (bytes([0]) + struct.pack('<b', -1), 3))):
        out += (_text(f'mat{index}') + _text('') + struct.pack('<4f3ff3f', *DIFFUSE[index], 1, 1, 1, 5, 0.5, 0.5, 0.5)
                + bytes([1]) + struct.pack('<4ff', 0, 0, 0, 1, 1) + struct.pack('<bb', index, -1) + bytes([0])
                + toon + _text('') + struct.pack('<i', count))
    flags = 0x0020 | 0x0100 | 0x0400 | 0x0800 | 0x2000  # tail by offset (0x0001 not set)
    out += struct.pack('<i', 2)
    out += _text('センター') + _text('center') + struct.pack('<3fhiHh', 0, 0, 0, -1, 0, 0x0001, 1)
    out += (_text('IK') + _text('ik') + struct.pack('<3fhiH', 0, 1, 0, 0, 0, flags) + struct.pack('<3f', 0, 0, 1)
            + struct.pack('<hf', 0, 1.0) + struct.pack('<3f', 1, 0, 0) + struct.pack('<6f', 1, 0, 0, 0, 0, 1)
            + struct.pack('<i', 0) + struct.pack('<hifi', 0, 40, 1.0, 2)
            + struct.pack('<hB6f', 0, 1, -1, 0, 0, 1, 0, 0) + struct.pack('<hB', 1, 0))

    def material_entry(index, op, values):
        return struct.pack('<bB', index, op) + struct.pack('<28f', *values)

    halve = (0.5, 0.5, 0.5, 1.0) + (1.0,) * 24  # multiply: the diffuse colour halved, the rest unchanged
    hide = (0.0, 0.0, 0.0, -1.0) + (0.0,) * 24  # add: the diffuse alpha to 0, a part hidden
    morphs = [
        _morph('uvA', 3, [struct.pack('<H4f', v, du, dv, 0, 0) for v, du, dv in UV_A]),
        _morph('vtx', 1, [struct.pack('<H3f', 0, 1, 0, 0), struct.pack('<H3f', 5, 0, 2, 0)]),
        _morph('mat', 8, [material_entry(0, 0, halve), material_entry(1, 1, hide)]),
        _morph('uv1', 4, [struct.pack('<H4f', 3, 0.1, 0.1, 0, 0)]),
        _morph('bone', 2, [struct.pack('<h3f4f', 0, 0, 0, 0, 0, 0, 0, 1)]),
        _morph('grp', 0, [struct.pack('<bf', i, w) for i, w in ((0, 0.5), (1, 1.0), (2, 1.0), (3, 1.0), (4, 1.0))]),
        _morph('outer', 0, [struct.pack('<bf', 5, 0.5)]),
        _morph('self', 0, [struct.pack('<bf', 7, 1.0), struct.pack('<bf', 0, 1.0)]),
        _morph('flip', 9, [struct.pack('<bf', 0, 1.0)]),
        _morph('impulse', 10, [struct.pack('<bB6f', 0, 0, 0, 0, 0, 0, 0, 0)]),
    ]
    out += struct.pack('<i', len(morphs)) + b''.join(morphs)
    out += struct.pack('<iii', 0, 0, 0)  # display frames, rigid bodies, joints
    return bytes(out)


class TempFolder(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory(dir=SCRATCH)
        self.root = Path(self.tmp.name)
        self.pmx = self.root / 'model.pmx'
        self.pmx.write_bytes(synthetic_pmx())

    def tearDown(self):
        self.tmp.cleanup()


@unittest.skipUnless(NUMERIC, 'needs numpy, scipy and Pillow (rpai requirements)')
class UvMorphTests(TempFolder):
    def test_the_synthetic_model_reads_as_written(self):
        model = pmx.read_pmx(self.pmx)
        self.assertEqual((model.name, model.name_en), ('模型', 'Model'))
        np.testing.assert_allclose(model.uv, UV, atol=1e-6)
        self.assertEqual(model.faces.tolist(), [list(f) for f in FACES])
        self.assertEqual([(m.face_start, m.face_count) for m in model.materials], [(0, 2), (2, 1)])
        self.assertEqual(model.textures, ['a.png', 'sub\\b.png'])

    def test_read_uv_morphs_expands_groups_and_keeps_only_base_uv_morphs(self):
        indices = [v for v, _, _ in UV_A]
        offsets = np.array([(du, dv) for _, du, dv in UV_A], np.float32)
        for names, weight in ((['uvA'], 1.0), (['grp'], 0.5), (['outer'], 0.25), (['self'], 1.0)):
            morphs = pmx.read_uv_morphs(self.pmx, names)
            self.assertEqual(list(morphs), ['uvA'], names)
            self.assertEqual(morphs['uvA'][0].tolist(), indices, names)
            np.testing.assert_allclose(morphs['uvA'][1], offsets * weight, atol=1e-6, err_msg=str(names))
        # a vertex morph and an additional-UV morph move no base UV
        self.assertEqual(pmx.read_uv_morphs(self.pmx, ['vtx', 'uv1', 'bone', 'flip', 'impulse']), {})
        with self.assertRaises(KeyError):
            pmx.read_uv_morphs(self.pmx, ['[Morph2]'])

    def model(self, positions=True):
        def material(index, start, count):
            return pmx.PmxMaterial(
                index=index, name=f'm{index}', name_en='', diffuse=(1, 1, 1, 1), specular=(0, 0, 0), specular_power=1,
                ambient=(0, 0, 0), flags=0, texture=0, sphere=-1, sphere_mode=0, toon_shared=True, toon=0, memo='',
                face_start=start, face_count=count)

        uv =np.array([(0.1, 0.1), (0.3, 0.1), (0.1, 0.3), (0.3, 0.3), (0.2, 0.45), (0.4, 0.45)], np.float32)
        faces = np.array([(0, 1, 2), (2, 3, 4), (3, 4, 5), (0, 2, 5)], np.int64)
        return pmx.PmxModel(path=self.pmx, name='m', name_en='m', uv=uv, faces=faces, textures=['a.png'],
                            materials=[material(0, 0, 2), material(1, 2, 2)],
                            positions=np.arange(18, dtype=np.float32).reshape(6, 3) if positions else None)

    def test_with_uv_morphs_adds_each_moved_triangle_after_its_materials_own(self):
        model = self.model()
        a = (np.array([0, 1, 2, 3]), np.full((4, 2), (0.5, 0.0), np.float32))
        b = (np.array([3, 4, 5]), np.full((3, 2), (0.0, 0.25), np.float32))
        out = pmx.with_uv_morphs(model, {'A': a, 'B': b})
        # A's copies of vertices 0-3 are 6-9, B's of vertices 3-5 are 10-12
        self.assertEqual(len(out.uv), 13)
        np.testing.assert_allclose(out.uv[6:10], model.uv[:4] + (0.5, 0.0))
        np.testing.assert_allclose(out.uv[10:13], model.uv[3:6] + (0.0, 0.25))
        np.testing.assert_array_equal(out.positions[6:10], model.positions[:4])
        np.testing.assert_array_equal(out.positions[10:13], model.positions[3:6])
        # material 0: (0, 1, 2) moves whole under A, (2, 3, 4) under neither; material 1: (3, 4, 5) under B
        self.assertEqual(out.material_triangles(out.materials[0]).tolist(), [[0, 1, 2], [2, 3, 4], [6, 7, 8]])
        self.assertEqual(out.material_triangles(out.materials[1]).tolist(), [[3, 4, 5], [0, 2, 5], [10, 11, 12]])
        self.assertEqual([(m.index, m.name, m.face_start, m.face_count) for m in out.materials],
                         [(0, 'm0', 0, 3), (1, 'm1', 3, 3)])
        # the source model is left as it was
        self.assertEqual((len(model.uv), len(model.faces)), (6, 4))
        self.assertEqual([(m.face_start, m.face_count) for m in model.materials], [(0, 2), (2, 2)])

    def test_with_uv_morphs_without_morphs_or_positions(self):
        model = self.model(positions=False)
        self.assertIs(pmx.with_uv_morphs(model, {}), model)
        out = pmx.with_uv_morphs(model, {'A': (np.array([0, 1, 2]), np.full((3, 2), 0.5, np.float32))})
        self.assertIsNone(out.positions)
        self.assertEqual(out.material_triangles(out.materials[0]).tolist(), [[0, 1, 2], [2, 3, 4], [6, 7, 8]])

    def test_the_switched_half_of_the_sheet_is_rasterised(self):
        # Before uv_morphs, the half a UV morph slides onto was left to gutter fill.
        model = pmx.read_pmx(self.pmx)
        before = uvmask.rasterize(model, {0: 'cloth'}, 64, 64)[1]
        morphed = pmx.with_uv_morphs(model, pmx.read_uv_morphs(self.pmx, ['uvA']))
        ids, after = uvmask.rasterize(morphed, {0: 'cloth'}, 64, 64)
        self.assertFalse(before[:, 36:].any())
        self.assertTrue(after[:, 36:].any())
        np.testing.assert_array_equal(after[:, :32], before[:, :32])
        self.assertTrue((ids[after] == CLASS_ID['cloth']).all())


class BakeMorphTests(TempFolder):
    def bake(self, *args):
        with patch.object(sys, 'argv', ['bake_morph.py', *map(str, args)]), \
                contextlib.redirect_stdout(io.StringIO()) as printed:
            code = bake_morph.main()
        return code, printed.getvalue()

    def test_a_group_is_baked_into_a_copy(self):
        out = self.root / 'model_second.pmx'
        code, printed = self.bake(self.pmx, 'grp', out, 'Second')
        self.assertEqual(code, 0, printed)
        self.assertIn('applied uvA (type 3, 3 offsets, weight 0.5)', printed)
        self.assertIn('skipped uv1 (type 4)', printed)
        self.assertIn('skipped bone (type 2)', printed)
        source, baked = bake_morph.read(self.pmx), bake_morph.read(out)
        self.assertEqual(len(baked['vertex_at']), len(UV))
        self.assertEqual([m['name'] for m in baked['morphs']], [m['name'] for m in source['morphs']])
        # the group's own weights are 0 in the copy, so it changes nothing there
        self.assertEqual([w for _, w in baked['morphs'][5]['offsets']], [0.0] * 5)

        def vertex(data, at):
            return struct.unpack_from('<3f', data, at), struct.unpack_from('<2f', data, at + 24)

        moved_uv = {v: (du * 0.5, dv * 0.5) for v, du, dv in UV_A}
        moved_position = {0: (1.0, 0.0, 0.0), 5: (0.0, 2.0, 0.0)}
        for i, (src_at, out_at) in enumerate(zip(source['vertex_at'], baked['vertex_at'])):
            position, uv = vertex(source['data'], src_at)
            position2, uv2 = vertex(baked['data'], out_at)
            du, dv = moved_uv.get(i, (0.0, 0.0))
            self.assertAlmostEqual(uv2[0], uv[0] + du, places=6)
            self.assertAlmostEqual(uv2[1], uv[1] + dv, places=6)
            for axis in range(3):
                self.assertAlmostEqual(position2[axis], position[axis] + moved_position.get(i, (0, 0, 0))[axis],
                                       places=5)

        def diffuse(model, index):
            return struct.unpack_from('<4f', model['data'], model['materials'][index][1])

        for got, want in zip(diffuse(baked, 0), (0.4, 0.3, 0.2, 1.0)):  # multiplied
            self.assertAlmostEqual(got, want, places=6)
        self.assertEqual(diffuse(baked, 1)[3], 0.0)  # added, clamped: the part is hidden
        if NUMERIC:
            model = pmx.read_pmx(out)
            self.assertEqual((model.name, model.name_en), ('Second', 'Second'))
            self.assertEqual(model.faces.tolist(), [list(f) for f in FACES])

    def test_refusals(self):
        self.assertEqual(self.bake(self.pmx, '[Morph2]', self.root / 'x.pmx', 'X')[0], 1)
        self.assertEqual(self.bake(self.pmx, 'grp', self.pmx, 'X')[0], 2)
        self.assertEqual(self.bake(self.pmx, 'grp')[0], 2)
        self.assertFalse((self.root / 'x.pmx').exists())


def signature_before_2026_12_01(raw, assignment, regions, presets, normal_map=None, extra=None):
    """cli._signature as it was on 2026-11-17, before flags, uv_morphs and region masks joined it."""
    used = set(assignment.values()) | {'default'} | {r['class'] for r in regions}
    payload = {'v': __version__, 'raw': raw, 'height': False, 'gutter': compose.GUTTER_VERSION,
               'classes': {str(i): c for i, c in sorted(assignment.items())},
               'params': {c: class_params(c, presets) for c in sorted(used)}}
    if regions:
        payload['regions'] = regions
    if normal_map is not None:
        stat = normal_map.stat()
        payload['normal_map'] = [str(normal_map), stat.st_size, int(stat.st_mtime), compose.RELIEF_VERSION]
    for kind, path in sorted((extra or {}).items()):
        stat = path.stat()
        payload['authored_' + kind] = [str(path), stat.st_size, int(stat.st_mtime)]
    return hashlib.sha1(json.dumps(payload, sort_keys=True, ensure_ascii=False).encode()).hexdigest()


@unittest.skipUnless(NUMERIC, 'needs numpy, scipy and Pillow (rpai requirements)')
class SignatureTests(TempFolder):
    ASSIGNMENT = {0: 'cloth', 3: 'metal'}
    REGIONS = [{'texture': 'a.png', 'within': ['cloth'], 'class': 'gem', 'hue': [180, 240]}]

    def setUp(self):
        super().setUp()
        self.ctx = SimpleNamespace(settings=config.Settings())
        self.presets = {'cloth': {'rough': 0.6}}
        self.normal = self.root / 'n.png'
        self.normal.write_bytes(b'n' * 10)
        self.rough = self.root / 'r.png'
        self.rough.write_bytes(b'r' * 20)

    def test_a_sheet_without_the_new_keys_keeps_its_signature(self):
        # Nothing regenerates when rpai is updated: generate passes flags={} for such a sheet.
        for regions, normal_map, extra in (([], None, None), (self.REGIONS, None, None), ([], self.normal, None),
                                           (self.REGIONS, self.normal, {'roughness': self.rough})):
            want = signature_before_2026_12_01('raw0', self.ASSIGNMENT, regions, self.presets, normal_map, extra)
            self.assertEqual(cli._signature(self.ctx, 'raw0', self.ASSIGNMENT, regions, self.presets, normal_map,
                                            extra), want)
            self.assertEqual(cli._signature(self.ctx, 'raw0', self.ASSIGNMENT, regions, self.presets, normal_map,
                                            extra, {}), want)

    def test_flags_uv_morphs_and_masks_regenerate_the_sheet(self):
        plain = cli._signature(self.ctx, 'raw0', self.ASSIGNMENT, [], self.presets)
        seen = {plain}
        for flags in ({'ai_detail': True}, {'normal_convention': 'DirectX'},
                      {'normal_convention': 'DirectX', 'ai_detail': True}):
            seen.add(cli._signature(self.ctx, 'raw0', self.ASSIGNMENT, [], self.presets, None, None, flags))
        morphed = SimpleNamespace(settings=config.Settings(uv_morphs=['[Morph2]']))
        seen.add(cli._signature(morphed, 'raw0', self.ASSIGNMENT, [], self.presets))
        self.assertEqual(len(seen), 5)

        mask = self.root / 'mask.png'
        rule = [dict(self.REGIONS[0], mask=str(mask))]
        missing = cli._signature(self.ctx, 'raw0', self.ASSIGNMENT, rule, self.presets)  # no file yet: no error
        mask.write_bytes(b'm' * 30)
        drawn = cli._signature(self.ctx, 'raw0', self.ASSIGNMENT, rule, self.presets)
        mask.write_bytes(b'm' * 31)
        redrawn = cli._signature(self.ctx, 'raw0', self.ASSIGNMENT, rule, self.presets)
        without = signature_before_2026_12_01('raw0', self.ASSIGNMENT, rule, self.presets)
        self.assertEqual(len({missing, drawn, redrawn, without}), 4)


@unittest.skipUnless(NUMERIC, 'needs numpy, scipy and Pillow (rpai requirements)')
class MaskRuleTests(TempFolder):
    def test_a_mask_limits_a_rule_to_its_white_texels(self):
        grey = np.zeros((16, 16), np.uint8)
        grey[4:12, 4:12] = 255  # the middle quarter, at any size: it is resized to the class map
        Image.fromarray(grey, 'L').save(self.root / 'mask.png')
        ids = np.full((32, 32), CLASS_ID['cloth'], np.uint8)
        rgba = np.full((32, 32, 4), 200, np.uint8)
        variable = '%RPAI_TEST_MASKS%' if os.name == 'nt' else '$RPAI_TEST_MASKS'
        rule = {'within': ['cloth'], 'class': 'metal', 'mask': f'{variable}/mask.png'}
        with patch.dict(os.environ, {'RPAI_TEST_MASKS': str(self.root)}):
            self.assertEqual(uvmask.rule_mask_path(rule['mask']), self.root / 'mask.png')
            out = uvmask.apply_regions(ids, rgba, [rule])
        metal = out == CLASS_ID['metal']
        self.assertTrue(metal[8:24, 8:24].all())
        self.assertFalse(metal[:6].any() or metal[26:].any() or metal[:, :6].any() or metal[:, 26:].any())

    def test_a_missing_mask_stops_the_run(self):
        ids = np.full((8, 8), CLASS_ID['cloth'], np.uint8)
        rule = {'within': ['cloth'], 'class': 'metal', 'mask': str(self.root / 'gone.png')}
        with self.assertRaises(FileNotFoundError):
            uvmask.apply_regions(ids, np.full((8, 8, 4), 200, np.uint8), [rule])


@unittest.skipUnless(NUMERIC, 'needs numpy, scipy and Pillow (rpai requirements)')
class FabricDetailTests(unittest.TestCase):
    SIZE = 64

    def raw(self, rough=0.95):
        """A game sheet's authored maps: flat normals, one roughness."""
        normal = np.zeros((self.SIZE, self.SIZE, 3), np.float32)
        normal[..., 2] = 1
        albedo = compose.Albedo(np.full((self.SIZE, self.SIZE, 4), 128, np.uint8), False, (self.SIZE, self.SIZE), False)
        return compose.RawMaps(albedo, normal, np.full((self.SIZE, self.SIZE), rough, np.float32), None, None,
                               frozenset({'normal', 'roughness'}))

    def roughness(self, cls, presets):
        ids = np.full((self.SIZE, self.SIZE), CLASS_ID[cls], np.uint8)
        maps, _ = compose.compose_maps(self.raw(), ids, config.Settings(presets=presets))
        values = np.unique(maps['roughness'])
        self.assertEqual(len(values), 1)
        return int(values[0]) / 255

    def test_rough_max_and_rough_own_adjust_a_games_roughness(self):
        self.assertAlmostEqual(self.roughness('cloth', {}), 0.95, delta=0.004)  # used as made
        self.assertAlmostEqual(self.roughness('cloth', {'cloth': {'rough_max': 0.85}}), 0.85, delta=0.004)
        self.assertAlmostEqual(self.roughness('metal', {'metal': {'rough': 0.2, 'rough_own': 1.0}}), 0.2, delta=0.004)
        self.assertAlmostEqual(self.roughness('metal', {'metal': {'rough': 0.2, 'rough_own': 0.5}}), 0.575, delta=0.004)

    def test_a_weave_changes_only_its_class(self):
        ids = np.full((self.SIZE, self.SIZE), CLASS_ID['metal'], np.uint8)
        ids[:, :self.SIZE // 2] = CLASS_ID['cloth']
        plain, _ = compose.compose_maps(self.raw(), ids, config.Settings())
        woven, _ = compose.compose_maps(self.raw(), ids, config.Settings(
            presets={'cloth': {'weave': 0.2, 'weave_period': 4, 'grain': 0.1, 'grain_scale': 16}}))
        np.testing.assert_array_equal(woven['normal'][:, 40:], plain['normal'][:, 40:])
        changed = (woven['normal'][:, :24] != plain['normal'][:, :24]).any(axis=2)
        self.assertGreater(changed.mean(), 0.9)
        np.testing.assert_array_equal(woven['roughness'], plain['roughness'])  # no weave_rough

    def test_the_fabric_heights_are_normalised(self):
        for height in (compose.weave_height((64, 64), 6), compose.grain_height((64, 64), 48)):
            self.assertAlmostEqual(float(height.mean()), 0.0, places=4)
            self.assertAlmostEqual(float(height.std()), 1.0, places=3)
            slopes = compose.unit_slopes(height)
            self.assertAlmostEqual(float(np.median(np.hypot(slopes[..., 0], slopes[..., 1]))), 1.0, places=3)
        np.testing.assert_array_equal(compose.weave_height((32, 32), 5), compose.weave_height((32, 32), 5))
        np.testing.assert_array_equal(compose.grain_height((32, 32), 20), compose.grain_height((32, 32), 20))


if __name__ == '__main__':
    unittest.main()
