"""Check the packaged light updater's submissions and the studio model that samples the lights. No game."""
import json
import lzma
import os
import shutil
import struct
import subprocess
import unittest
import zlib
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
LUA = shutil.which('luajit') or str(Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe')
HARNESS = REPO / 'tools/tests/light_updater_harness.lua'
UPDATER = REPO / 'packages/fixes/garrysmod/garrysmod/addons/remixbinary/lua/remixlua/cl/cl_rtx_light_updater.lua'
MODELS = UPDATER.parents[3] / 'models/rtx_lightupdater'


@unittest.skipUnless(Path(LUA).is_file(), 'LuaJIT is not installed')
class LightUpdaterTests(unittest.TestCase):
    def run_case(self, *scenario: str) -> None:
        for mode in ((None,) if scenario[0] in ('submission', 'fallback') else ('0', '1')):
            with self.subTest(scenario=scenario, fast=mode):
                env = os.environ.copy()
                if mode is None:
                    env.pop('NL_TEST_LIGHT_FAST', None)
                else:
                    env['NL_TEST_LIGHT_FAST'] = mode
                result = subprocess.run([LUA, str(HARNESS), str(UPDATER), *scenario], cwd=REPO, env=env,
                                        capture_output=True, encoding='utf-8', errors='replace', timeout=60)
                self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
                self.assertIn('PASS ' + ' '.join(scenario), result.stdout)

    def test_repeat_views_switch_models_in_place_on_each_side_of_the_threshold(self):
        for total in ('255', '256'):
            self.run_case('submission', total)

    def test_missing_or_overridden_models_and_failed_creation_draw_the_cone(self):
        for reason in ('missing', 'mounted', 'create'):
            self.run_case('fallback', reason)

    def test_steady_point_lights_are_drawn_in_view_near_the_eye_and_on_their_turn(self):
        self.run_case('bounded')

    def test_lights_near_a_lamp_or_a_lua_dynamic_light_never_stop(self):
        # The second review's finding: the runtime hands a light that stops to a new point light nearby.
        self.run_case('dynamic')
        self.run_case('dynamic', 'entity')

    def test_a_helper_that_may_set_a_texture_light_is_drawn_every_frame(self):
        # The review's finding: a texture light is a spot light for the runtime, dropped the frame it is not set.
        self.run_case('texture_light')
        self.run_case('texture_light', 'walls')

    def test_a_light_counts_only_from_a_leaf_that_can_see_its_cluster(self):
        # The engine's first test for a model's lights is the PVS of the model's leaf.
        for variant in ('strong', 'pvs', 'solid'):
            with self.subTest(variant=variant):
                self.run_case('texture_light', variant)

    def test_a_light_set_by_its_own_every_frame_helper_keeps_no_other_helper_drawn(self):
        self.run_case('spot_and_switched')
        self.run_case('spot_and_switched', 'walls')
        self.run_case('spot_and_switched', 'dim')

    def test_a_light_its_own_helper_does_not_set_keeps_its_neighbours_helpers_drawn(self):
        self.run_case('light_set_by_a_neighbour')
        self.run_case('light_set_by_a_neighbour', 'bright')

    def test_a_helper_that_sees_the_sky_along_the_sun_is_drawn_every_frame(self):
        self.run_case('sky')

    def test_runtime_options_in_rtx_conf_switch_the_list_off_or_shorten_the_turns(self):
        self.run_case('options')
        self.run_case('options', 'frames')

    def test_without_usable_world_lights_every_helper_is_drawn_every_frame(self):
        for variant in ((), ('mismatch',), ('layout',)):
            with self.subTest(variant=variant):
                self.run_case('no_world_lights', *variant)

    def test_batched_placement_preserves_searches_at_cell_edges(self):
        self.run_case('placement')

    def test_a_new_lamp_rebuilds_the_list_and_keeps_what_was_worked_out(self):
        self.run_case('rebuild')


class HelperModelTests(unittest.TestCase):
    def test_packaged_triangle_has_the_cones_lighting_inputs_and_a_real_studio_draw(self):
        files = {}
        index = json.loads((REPO / 'packages/fixes/files.json').read_bytes())['files']
        updater = UPDATER.read_text(encoding='utf-8')
        for ext in ('.mdl', '.vvd', '.dx80.vtx', '.dx90.vtx'):
            path = MODELS / ('sample' + ext)
            meta = index[path.relative_to(REPO / 'packages/fixes').as_posix()]
            packed = path.with_name(path.name + '.xz').read_bytes()
            if packed.startswith(b'version https://git-lfs.github.com/spec/v1'):
                self.assertIn(meta['stored_sha256'].encode(), packed)
                self.skipTest('studio model bytes are in Git LFS')
            files[ext] = data = lzma.decompress(packed)
            # A stale checksum would silently send every game down the cone path.
            name = 'sampleModel' if ext == '.mdl' else 'sample .. "' + ext + '"'
            self.assertIn(f'{{{name}, {len(data)}, "{zlib.crc32(data)}"}}', updater)

        mdl = files['.mdl']
        def word(data, offset):
            return struct.unpack_from('<I', data, offset)[0]

        def string(data, offset):
            return data[offset:data.index(0, offset)]

        self.assertEqual(struct.unpack_from('<4sI', mdl), (b'IDST', 48))
        self.assertEqual(string(mdl, 12), b'rtx_lightupdater/sample.mdl')
        # Float32 values from the shipped v44 cone; the idle bounds supply the zero view box.
        bounds = struct.pack('<6f', -9.010474205, -9.028276443, -9.028276443,
                             8.887884140, 9.010473251, 9.010473251)
        self.assertEqual(mdl[92:104], struct.pack('<3f', -0.0612950325, -0.00890159607, -0.00890159607))
        self.assertEqual(mdl[104:152], bounds + bytes(24))
        self.assertEqual(struct.unpack_from('<II', mdl, 152), (1, 1))  # flags, bones
        self.assertEqual(word(mdl, word(mdl, 160) + 160), 0x500)  # hitbox and vertex at LOD 0
        self.assertEqual(word(mdl, 240), 0)  # attachments
        self.assertEqual(word(mdl, word(mdl, 400) + 8), 0)  # lighting attachment
        self.assertEqual(word(mdl, 188), 1)
        seq = word(mdl, 192)
        self.assertEqual(mdl[seq + 32:seq + 56], bounds)
        self.assertEqual(word(mdl, 204), 1)
        tex = word(mdl, 208)
        self.assertEqual(string(mdl, tex + word(mdl, tex)), b'cone_helper')
        self.assertEqual(word(mdl, 212), 1)
        self.assertEqual(string(mdl, word(mdl, word(mdl, 216))).replace(b'\\', b'/'), b'models/editor/')
        self.assertEqual(struct.unpack_from('<2I', mdl, 220), (1, 1))  # one skin reference and family
        self.assertEqual(struct.unpack_from('<H', mdl, word(mdl, 228))[0], 0)
        self.assertEqual(word(mdl, 232), 1)
        body = word(mdl, 236)
        self.assertEqual(word(mdl, body + 4), 1)
        model = body + word(mdl, body + 12)
        self.assertEqual(word(mdl, model + 72), 1)
        self.assertEqual(word(mdl, model + word(mdl, model + 76)), 0)  # mesh uses that skin reference

        checksum = word(mdl, 8)
        vvd = files['.vvd']
        self.assertEqual(struct.unpack_from('<4s4I', vvd), (b'IDSV', 4, checksum, 1, 3))
        verts = word(vvd, 56)
        positions = [struct.unpack_from('<3f', vvd, verts + i * 48 + 16) for i in range(3)]
        a, b, c = positions
        # A duplicate or collinear triangle need not produce a usable draw.
        cross_z = (b[0] - a[0]) * (c[1] - a[1]) - (b[1] - a[1]) * (c[0] - a[0])
        self.assertGreater(abs(cross_z), 1)
        for ext in ('.dx80.vtx', '.dx90.vtx'):
            vtx = files[ext]
            self.assertEqual(struct.unpack_from('<II', vtx, 16), (checksum, 1))  # same model, one LOD
            self.assertEqual(word(vtx, word(vtx, 24)), 0)  # no LOD material replacement
            node = 28  # count and relative offset of body part, then model, LOD, mesh and strip group
            self.assertEqual(word(vtx, node), 1)
            node = word(vtx, node + 4)
            for level in ('model', 'LOD', 'mesh', 'strip group'):
                self.assertEqual(word(vtx, node), 1, level)
                node += word(vtx, node + 4)
            nverts, _, nindices, indices, nstrips, strip, flags = struct.unpack_from('<6IB', vtx, node)
            self.assertEqual((nverts, nindices, nstrips, flags), (3, 3, 1, 2))  # hardware skinned
            self.assertEqual(set(struct.unpack_from('<3H', vtx, node + indices)), {0, 1, 2})
            self.assertEqual(struct.unpack_from('<4IHB', vtx, node + strip), (3, 0, 3, 0, 1, 1))


if __name__ == '__main__':
    unittest.main()
