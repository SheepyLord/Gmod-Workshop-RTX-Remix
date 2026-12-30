"""Tests for tools/remix_defaults.py: ordinary options take the stronger file's value, texture-hash
sets combine as Remix layers do (adds, removes, removals kept as -tokens)."""
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'tools'))
import remix_defaults as rd  # noqa: E402


class RemixDefaultsTest(unittest.TestCase):
    def setUp(self):
        self.root = Path(tempfile.mkdtemp(dir=REPO / 'out' / 'tmp' if (REPO / 'out' / 'tmp').is_dir() else None))

    def tearDown(self):
        shutil.rmtree(self.root, ignore_errors=True)

    def write(self, name, text):
        path = self.root / name
        path.write_text(text, encoding='utf-8')
        return path

    def test_later_files_win_for_ordinary_options(self):
        weak = self.write('rtx.conf', '# comment\nrtx.a = 1\nrtx.b = 0.5, 0.5, 0.5\n')
        strong = self.write('user.conf', 'rtx.a = 2\nrtx.c = True\n')
        merged, origin = rd.merge([weak, strong])
        self.assertEqual(merged, {'rtx.a': '2', 'rtx.b': '0.5, 0.5, 0.5', 'rtx.c': 'True'})
        self.assertEqual(origin['rtx.a'], 'user.conf')
        self.assertEqual(list(merged), ['rtx.a', 'rtx.b', 'rtx.c'])  # first-seen order

    def test_hash_sets_combine_like_remix_layers(self):
        weak = self.write('rtx.conf', 'rtx.decalTextures = 0xAA, 0xBB, -0xCC, -0xDD\n')
        strong = self.write('user.conf', 'rtx.decalTextures = 0xCC, -0xBB, 0xEE\n')
        merged, _ = rd.merge([weak, strong])
        tokens = [t.strip() for t in merged['rtx.decalTextures'].split(',')]
        # 0xBB removed by the stronger file, 0xCC added back, 0xDD stays removed (from the built-in list).
        self.assertEqual(sorted(t for t in tokens if not t.startswith('-')), ['0xAA', '0xCC', '0xEE'])
        self.assertEqual(sorted(t for t in tokens if t.startswith('-')), ['-0xBB', '-0xDD'])

    def test_a_non_hash_value_replaces_a_set(self):
        weak = self.write('rtx.conf', 'rtx.x = 0xAA, 0xBB\n')
        strong = self.write('user.conf', 'rtx.x = \n')
        merged, _ = rd.merge([weak, strong])
        self.assertEqual(merged['rtx.x'], '')

    def test_main_writes_the_layer_and_refuses_missing_inputs(self):
        weak = self.write('dxvk.conf', 'd3d9.shaderModel = 0\n')
        out = self.root / 'out' / 'defaults.conf'
        self.assertEqual(rd.main([str(weak), '--out', str(out)]), 0)
        text = out.read_text(encoding='utf-8')
        self.assertIn('d3d9.shaderModel = 0', text)
        self.assertTrue(text.startswith('# Remix defaults'))
        self.assertEqual(rd.main([str(self.root / 'missing.conf'), '--out', str(out)]), 1)

    def test_frame_generation_is_left_off_whatever_the_classic_install_had(self):
        # The classic install's DLSS-G at 3x crashed RTX 30, RTX 40 and AMD GPUs (ADR 0037).
        classic = self.write('user.conf', 'rtx.frameGenerationType = 1\nrtx.dlfg.enable = True\n'
                                          'rtx.dlfg.maxInterpolatedFrames = 2\nrtx.qualityDLSS = 1\n')
        out = self.root / 'out' / 'defaults.conf'
        self.assertEqual(rd.main([str(classic), '--out', str(out)]), 0)
        lines = out.read_text(encoding='utf-8').splitlines()
        for line in ('rtx.frameGenerationType = 0', 'rtx.dlfg.enable = False', 'rtx.dlfg.maxInterpolatedFrames = 1',
                     'rtx.qualityDLSS = 1'):
            self.assertIn(line, lines)
        self.assertNotIn('rtx.frameGenerationType = 1', lines)

    def test_path_bounces_are_pinned_whatever_the_inputs_say(self):
        # ADR 0051: 1 to 12. The classic install had other values; they were once typed into the
        # shipped layer by hand, so a regeneration from the classic files would have lost them.
        classic = self.write('user.conf', 'rtx.pathMaxBounces = 16\nrtx.pathMinBounces = 0\nrtx.qualityDLSS = 1\n')
        out = self.root / 'defaults.conf'
        self.assertEqual(rd.main([str(classic), '--out', str(out)]), 0)
        values = rd.read_conf(out)
        self.assertEqual((values['rtx.pathMinBounces'], values['rtx.pathMaxBounces']), ('1', '12'))
        self.assertEqual(values['rtx.qualityDLSS'], '1')
        # Pinned without any input naming them, too.
        empty = self.write('rtx.conf', '# nothing\n')
        self.assertEqual(rd.main([str(empty), '--out', str(out)]), 0)
        self.assertEqual(rd.read_conf(out)['rtx.pathMaxBounces'], '12')

    def test_source_eyes_are_shaded_whatever_the_inputs_say(self):
        # ADR 0220 (GitHub issue 1): Remix's eye shading is on, so Source eyes show their irises; a file that turns
        # it off does not decide the package's default (the player's own rtx.conf and user.conf still do, later).
        classic = self.write('rtx.conf', 'rtx.eye.enable = False\nrtx.eye.irisRadius = 0.2\n')
        out = self.root / 'defaults.conf'
        self.assertEqual(rd.main([str(classic), '--out', str(out)]), 0)
        values = rd.read_conf(out)
        self.assertEqual(values['rtx.eye.enable'], 'True')
        self.assertEqual(values['rtx.eye.irisRadius'], '0.2')
        empty = self.write('dxvk.conf', '# nothing\n')
        self.assertEqual(rd.main([str(empty), '--out', str(out)]), 0)
        self.assertEqual(rd.read_conf(out)['rtx.eye.enable'], 'True')

    def test_the_radiance_cache_learns_the_light_itself_whatever_the_inputs_say(self):
        # ADR 0730: with the renderer's own True the cache learns light divided by what a surface reflects. A see-through
        # texel reflects next to nothing and shows what lies behind it, so near a character's hair the shade lost its
        # warm light. A file that names the old value does not bring that back.
        key = 'rtx.neuralRadianceCache.learnIrradiance'
        classic = self.write('rtx.conf', key + ' = True\nrtx.neuralRadianceCache.qualityPreset = 2\n')
        out = self.root / 'defaults.conf'
        self.assertEqual(rd.main([str(classic), '--out', str(out)]), 0)
        values = rd.read_conf(out)
        self.assertEqual(values[key], 'False')
        self.assertEqual(values['rtx.neuralRadianceCache.qualityPreset'], '2')
        empty = self.write('dxvk.conf', '# nothing\n')
        self.assertEqual(rd.main([str(empty), '--out', str(out)]), 0)
        self.assertEqual(rd.read_conf(out)[key], 'False')
        # The smaller tiers' layers lie above this one and must not take it back.
        for tier in ('low.conf', 'medium.conf'):
            self.assertNotIn(key, rd.read_conf(REPO / 'packages' / 'runtime' / 'layers' / tier))

    def test_the_packaged_layer_is_what_the_generator_makes_of_it(self):
        # The shipped layer is regenerated from itself (remix_defaults.py.md): byte for byte the same,
        # so no value in it is typed by hand where the generator would put another.
        layer = REPO / 'packages' / 'runtime' / 'layers' / 'classic_remix_defaults.conf'
        out = self.root / 'regenerated' / 'classic_remix_defaults.conf'
        self.assertEqual(rd.main([str(layer), '--out', str(out)]), 0)
        self.assertEqual(out.read_bytes(), layer.read_bytes())
        for key, value in rd.PINNED.items():
            self.assertEqual(rd.read_conf(layer)[key], value, key)

    def test_smoke_and_spray_are_sprites_not_decals(self):
        # ADR 0571: Remix paints a decal on whatever lies behind it, however far away. The classic install had the pictures of
        # smoke, spray and rain in its decal list, so the smoke of an explosion over a lake was painted on the water.
        smoke, wall = '0x2CB02C7BB3702A1F', '0x59058CADCABB5612'
        self.assertIn(smoke, rd.SPRITES)
        classic = self.write('user.conf', f'rtx.decalTextures = {smoke.lower()}, {wall}, -0xDD\n'
                                          f'rtx.dynamicDecalTextures = {smoke}\nrtx.particleTextures = 0xAA, -{smoke}, -0xBB\n')
        out = self.root / 'defaults.conf'
        self.assertEqual(rd.main([str(classic), '--out', str(out)]), 0)
        values = rd.read_conf(out)
        self.assertEqual(values['rtx.decalTextures'], f'{wall}, -0xDD')
        self.assertEqual(values['rtx.dynamicDecalTextures'], '')
        particles = [t.strip() for t in values['rtx.particleTextures'].split(',')]
        self.assertEqual(particles, ['0xAA', *rd.SPRITES, '-0xBB'])
        # and so it is in the layer that ships
        shipped = rd.read_conf(REPO / 'packages' / 'runtime' / 'layers' / 'classic_remix_defaults.conf')
        lists = {key: {t.strip().lower() for t in value.split(',')} for key, value in shipped.items() if 'textures' in key.lower()}
        for picture, name in rd.SPRITES.items():
            self.assertRegex(picture, r'^0x[0-9A-F]{16}$')
            self.assertIn(picture.lower(), lists['rtx.particleTextures'], name)
            for key in lists:
                if 'decal' in key.lower():
                    self.assertNotIn(picture.lower(), lists[key], f'{name} in {key}')

    def test_options_no_runtime_declares_are_left_out(self):
        # R2, ADR 0447: the classic install's dxvk.conf (the RTX fixes' stock file) set 14 options of NVIDIA's older
        # Remix and its user layer a nightly's rtx.occluderTextures; neither the classic runtime nor any later one of
        # this package declares them. A merge leaves them out, so a runtime that named them again could not pick up
        # values the classic install no longer used; the options around them are kept.
        self.assertEqual(len(rd.INERT), 15)
        classic = self.write('dxvk.conf', 'rtx.tonemap.finalizeWithACES = True\nrtx.bloom.intensity = 0.01\n'
                             'rtx.bloom.luminanceThreshold = 0.5\nrtx.autoExposure.evMinValue = -3.45\n'
                             'rtx.autoExposure.targetAdaptedYf = 0.18\n')
        user = self.write('user.conf', 'rtx.occluderTextures = 0xC8B5FA72B85EADC1, -0x465840E74A5DED7D\n')
        out = self.root / 'defaults.conf'
        self.assertEqual(rd.main([str(classic), str(user), '--out', str(out)]), 0)
        values = rd.read_conf(out)
        for key in ('rtx.tonemap.finalizeWithACES', 'rtx.bloom.intensity', 'rtx.autoExposure.evMinValue',
                    'rtx.occluderTextures'):
            self.assertNotIn(key, values)
        self.assertEqual(values['rtx.bloom.luminanceThreshold'], '0.5')
        self.assertEqual(values['rtx.autoExposure.targetAdaptedYf'], '0.18')
        layer = REPO / 'packages' / 'runtime' / 'layers'
        for path in layer.glob('*.conf'):
            self.assertFalse(set(rd.read_conf(path)) & rd.INERT, path.name)

    def test_captured_player_categories_do_not_hide_shared_world_models(self):
        classic = self.write('classic.conf', 'rtx.playerModelTextures = 0xAA, 0xBB\n'
                             'rtx.playerModelBodyTextures = 0xCC\nrtx.decalTextures = 0xDD\n')
        out = self.root / 'defaults.conf'
        self.assertEqual(rd.main([str(classic), '--out', str(out)]), 0)
        values = rd.read_conf(out)
        self.assertEqual(values['rtx.playerModelTextures'], '')
        self.assertEqual(values['rtx.playerModelBodyTextures'], '')
        self.assertEqual(values['rtx.playerModel.enableInPrimarySpace'], 'False')
        self.assertEqual(values['rtx.decalTextures'], '0xDD')

    def test_the_players_copies_are_the_players_at_any_distance(self):
        # GitHub issues 39 and 40 (ADR 0393, a guard): past Remix's own 34 and 64 units from the body piece, measured
        # between transforms, a player-model piece becomes an ordinary object in the camera's view. A file with Remix's
        # distances does not decide the package's.
        classic = self.write('user.conf', 'rtx.playerModel.horizontalDetectionDistance = 34\n'
                             'rtx.playerModel.verticalDetectionDistance = 64\nrtx.playerModel.eyeHeight = 64\n')
        out = self.root / 'defaults.conf'
        self.assertEqual(rd.main([str(classic), '--out', str(out)]), 0)
        values = rd.read_conf(out)
        self.assertEqual(values['rtx.playerModel.horizontalDetectionDistance'], '1000000')
        self.assertEqual(values['rtx.playerModel.verticalDetectionDistance'], '1000000')
        self.assertEqual(values['rtx.playerModel.eyeHeight'], '64')
        # Farther than any map reaches (twice 32768 units), and pinned with no input naming them.
        self.assertGreater(float(rd.PLAYER_DETECTION['rtx.playerModel.horizontalDetectionDistance']), 2 * 32768)
        empty = self.write('rtx.conf', '# nothing\n')
        self.assertEqual(rd.main([str(empty), '--out', str(out)]), 0)
        self.assertEqual(rd.read_conf(out)['rtx.playerModel.verticalDetectionDistance'], '1000000')


if __name__ == '__main__':
    unittest.main()
