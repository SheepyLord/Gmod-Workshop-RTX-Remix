"""The lens flare from the sun (runtime patch 0145, ADR 0442)."""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import runtime_patch_text as patches
from runtime_patch_unit import run_unit

SHAPES = 'src/dxvk/shaders/rtx/pass/post_fx/fork_lens_flare_shapes.h'
ARGS = 'src/dxvk/shaders/rtx/pass/post_fx/fork_lens_flare.h'
SHADER = 'src/dxvk/shaders/rtx/pass/post_fx/fork_lens_flare.comp.slang'
TEST = 'tests/rtx/unit/test_lens_flare.cpp'
HOOK = 'src/dxvk/rtx_render/rtx_fork_lens_flare.cpp'
OPTIONS = 'src/dxvk/rtx_render/rtx_fork_lens_flare.h'
CONTEXT = 'src/dxvk/rtx_render/rtx_context.cpp'
MENU = Path(__file__).resolve().parents[2] / 'companion' / 'nativeloader' / 'lua' / 'autorun' / 'client' / 'nativeloader_menu.lua'
LANGUAGES = ('zh-CN', 'zh-TW', 'ja', 'ko', 'fr', 'ru')
LABELS = ('Lens Flare Enabled', 'Lens Flare Intensity', 'Lens Flare Ghosts', 'Lens Flare Rays')


class LensFlareTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.patch = patches.read(patches.one_patch(145))

    def test_shapes(self):
        """The fork's own test: the keep-out zone, the aperture, six spikes, the strength rule and a bound."""
        output = run_unit(TEST, SHAPES)
        self.assertIn('all checks passed', output)

    def test_after_motion_blur_before_tonemapping(self):
        lines = [line for _, body in patches.hunks(patches.file_block(self.patch, CONTEXT)) for line in body]
        text = '\n'.join(lines)
        blur = text.index('dispatchPostFxMotionBlur(rtOutput);')
        flare = text.index('+        fork_hooks::dispatchLensFlare(*this, rtOutput);')
        tonemap = text.index('dispatchToneMapping(rtOutput', flare)
        self.assertLess(blur, flare)
        self.assertLess(flare, tonemap)

    def test_one_dispatch_reads_what_it_never_writes(self):
        """Every workgroup reads the light's disc before it writes, and nothing within the disc plus 1.5 is written."""
        text = patches.rebuilt(SHADER)
        gather = text.index('sharedLight[index] = light;')
        keepOut = text.index('if (distance(at, lightPixel) <= cb.lightRadiusPixels + kLensFlareKeepOutPixels) return;')
        write = text.index('Color[pixel] = float4(color.rgb + flare / exposure, color.a);')
        self.assertLess(gather, keepOut)
        self.assertLess(keepOut, write)
        self.assertEqual(text.count('Color[pixel] ='), 1)
        self.assertIn('static const float kLensFlareKeepOutPixels = 1.5f;', patches.rebuilt(SHAPES))
        self.assertIn('#define LENS_FLARE_TILE_SIZE 16', patches.rebuilt(ARGS))

    def test_gates(self):
        text = patches.rebuilt(HOOK)
        for gate in ('DxvkPostFx::enable()', 'LensFlareOptions::enableLensFlare()', 'metaPoster().holdsEffects()',
                     'metaVr().active()', 'if (!(clip.w > 1e-6))', 'brightestDistantLight(ctx)',
                     'optionFloat("rtx.tonemap.exposureBias", 0.0f)', 'optionBool("rtx.autoExposure.enabled", true)'):
            self.assertIn(gate, text)
        # The light's direction is the way its light travels: the sun lies the other way.
        self.assertIn('const Vector3 toLight = -light->getDirection();', text)

    def test_options_and_their_texts(self):
        self.assertRegex(patches.rebuilt(OPTIONS), r'RTX_OPTION\("rtx\.postfx", bool, enableLensFlare, true,')
        rows = patches.added_lines(self.patch, 'RtxOptions.md')
        for row in ('|rtx.postfx.enableLensFlare|bool|True|||', '|rtx.postfx.lensFlareIntensity|float|1|0|4|',
                    '|rtx.postfx.lensFlareGhosts|float|1|0|4|', '|rtx.postfx.lensFlareStarburst|float|1|0|4|',
                    '|rtx.postfx.lensFlareThreshold|float|32|1|100000|'):
            self.assertIn(row, rows)
        for language in LANGUAGES:
            added = patches.added_lines(self.patch, f'i18n/{language}.po')
            for label in LABELS:
                match = re.search(r'msgid "' + re.escape(label) + r'"\nmsgstr "([^"]+)"', added)
                self.assertTrue(match, f'{language}: {label}')

    def test_the_tab_turns_it_off(self):
        """The RTX Remix tab's row sets the runtime option, in the post effects' group the package's Lua may set."""
        text = MENU.read_text(encoding='utf-8')
        self.assertIn('{ "lens_flare", "rtx.postfx.enableLensFlare", N("Lens flare"), "bool", nil,', text)
        self.assertLess(text.index('"post_effects", "rtx.postfx.enable"'), text.index('"lens_flare"'))


if __name__ == '__main__':
    unittest.main()
