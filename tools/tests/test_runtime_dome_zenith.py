"""The reflection cloud dome's rows near the zenith and the nadir blurred along the azimuth (runtime patch 0144, ADR 0441)."""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import runtime_patch_text as patches
from runtime_patch_unit import run_unit

HEADER = 'src/dxvk/shaders/rtx/pass/numos/numos_dome_zenith.h'
BINDINGS = 'src/dxvk/shaders/rtx/pass/numos/numos_dome_zenith_bindings.h'
SHADER = 'src/dxvk/shaders/rtx/pass/numos/numos_dome_zenith.comp.slang'
TEST = 'tests/rtx/unit/test_numos_dome_zenith.cpp'
HOST = 'src/dxvk/rtx_render/rtx_numos.cpp'
OPTIONS = 'src/dxvk/rtx_render/rtx_numos.h'
# Before 0144 every reader of the dome got NUMOS's own texture.
OLD_COMMON = 'binder.bindView(BINDING_SKY_CLOUD_SECONDARY_LUT, out.cloudSecondaryLut);'
OLD_COMPOSITE = 'binder.bindView(COMPOSITE_SKY_CLOUD_SECONDARY_LUT_INPUT, out.cloudSecondaryLut);'


class DomeZenithTests(unittest.TestCase):
    def test_rows_and_rings(self):
        """The fork's own test: where the filter acts, its width, and the rings around the zenith as the reader reads them."""
        output = run_unit(TEST, HEADER)
        self.assertIn('all checks passed', output)
        rings = re.findall(r'ring\s+([\d.]+) degrees from the zenith: roughness ([\d.]+) before, ([\d.]+) after', output)
        self.assertEqual(len(rings), 6, output)
        for polar, before, after in rings:
            self.assertLess(float(after), .35 * float(before), f'the ring {polar} degrees from the zenith')

    def test_patch_moves_the_readers_to_the_copy(self):
        patch = patches.read(patches.one_patch(144))
        removed = patches.removed_lines(patch, HOST)
        self.assertIn(OLD_COMMON, removed)
        self.assertIn(OLD_COMPOSITE, removed)
        for path in (HEADER, BINDINGS, SHADER, TEST):
            self.assertIn('new file mode', patches.file_block(patch, path).split('@@', 1)[0], path)

    def test_host_binds_the_copy_after_the_bake(self):
        """rtx_numos.cpp as the series leaves it: the pass after NUMOS's frame bake, its copy in the dome's place."""
        text = patches.rebuilt(HOST)
        self.assertNotIn(OLD_COMMON, text)
        self.assertNotIn(OLD_COMPOSITE, text)
        self.assertIn('ctx.bindResourceView(BINDING_SKY_CLOUD_SECONDARY_LUT, m_rendering ? m_impl->cloudDome(out) : nullptr, nullptr);', text)
        self.assertIn('ctx.bindResourceView(COMPOSITE_SKY_CLOUD_SECONDARY_LUT_INPUT, m_impl->cloudDome(out), nullptr);', text)
        bake = text.index('impl.renderer.beginFrame(impl.gpu, inputs);')
        filtered = text.index('impl.filterDomeZenith(ctx, out);')
        self.assertLess(bake, filtered)
        self.assertLess(filtered, text.index('if (noHorizon) {', filtered))
        # The copy keeps the dome's mips, falls back to the dome when it is off, and goes with the sky's resources.
        body = text[text.index('void filterDomeZenith('):text.index('Rc<DxvkImageView> cloudDome(')]
        self.assertIn('RtxNumos::cloudDomeZenithFilter()', body)
        self.assertIn('out.args.cloudSecondaryLutEnable != 0u', body)
        # Every level below the top one, each by itself since patch 0161, so that other passes run beside them.
        self.assertIn('for (uint32_t level = 1; level < zenithDome.views.size(); ++level) {', body)
        self.assertIn('RtxMipmap::updateMipLevel(ctx, filtered, MipmapMethod::Gaussian, level);', body)
        self.assertIn('return zenithDomeCurrent ? zenithDome.view : gpu.getView(out.cloudSecondaryLut);', text)
        release = text[text.index('void RtxNumos::releaseResources('):]
        self.assertIn('impl.releaseZenithDome(ctx);', release[:release.index('impl.releaseHorizon();')])

    def test_shader_filters_only_tall_rows(self):
        text = patches.rebuilt(SHADER)
        self.assertIn('numosDomeRowSigma(float(texel.y), float(width), float(height))', text)
        copy = text.index('if (sigma < kNumosDomeMinSigma)')
        self.assertIn('filtered[texel] = dome.Load(int3(texel, 0));', text[copy:copy + 200])
        self.assertIn('const int last = 2 * radius + 1 > int(width) ? radius - 1 : radius;', text)
        self.assertIn('filtered[texel] = sum / total;', text)

    def test_option_is_on_by_default(self):
        text = patches.rebuilt(OPTIONS)
        self.assertRegex(text, r'RTX_OPTION\("rtx\.atmosphere\.numos", bool, cloudDomeZenithFilter, true,')
        options = patches.added_lines(patches.read(patches.one_patch(144)), 'RtxOptions.md')
        self.assertIn('|rtx.atmosphere.numos.cloudDomeZenithFilter|bool|True|||', options)


if __name__ == '__main__':
    unittest.main()
