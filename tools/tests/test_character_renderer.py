"""Renderer intent, raw option isolation and scene confirmation in the packaged runtime patches."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import runtime_patch_text as patches
from runtime_patch_unit import run_unit

RENDER = 'src/dxvk/rtx_render/'


class RendererIntentTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.patch = patches.read(patches.one_patch(267))

    def test_absolute_choices_reject_stale_acknowledgements(self):
        output = run_unit('tests/rtx/unit/test_gmod_intent.cpp', RENDER + 'rtx_gmod_intent.h')
        self.assertIn('GMod renderer intent passed', output)

    def test_only_an_explicit_click_sends_a_choice(self):
        gui = patches.added_lines(self.patch, 'src/dxvk/imgui/dxvk_imgui.cpp')
        local, original = gui.split('} else {', 1)
        self.assertIn('if (GmodRaster::coordinated())', local)
        self.assertIn('ImGui::BeginDisabled(offline)', local)
        self.assertIn('if (RemixGui::Checkbox("Raytracing Enabled", &tracing)) {', local)
        self.assertIn('GmodRaster::intent.click(view.ticket, !tracing)', local)
        for call in ('setDeferred', 'setImmediately', 'enableRaytracingObject()', 'NativeLoaderRasterV1'):
            self.assertNotIn(call, local)
        self.assertIn('&RtxOptions::enableRaytracingObject()', original)
        renderer = patches.rebuilt(RENDER + 'rtx_gmod_raster.cpp')
        api = renderer[renderer.index('__cdecl NativeLoaderRasterV1'):].split('if (action == 1', 1)[0]
        self.assertIn('intent.exchange', api)
        self.assertNotIn('s_request.store', api)
        self.assertNotIn('s_preferRaster.store', api)

    def test_previous_file_values_cannot_stop_the_dual_shader_profile(self):
        manager = patches.added_lines(self.patch, RENDER + 'rtx_option_manager.cpp')
        self.assertIn('env::isGarrysMod() && RtxOptionLayer::getMergedConfig().getOption<bool>("d3d9.gmodSourceShaders", false)', manager)
        self.assertIn('getOptionByFullName("rtx.enableRaytracing")', manager)
        self.assertIn('m_flags.fetch_or(RtxOptionFlags::NoSave)', manager)
        self.assertIn('entry.second->hasSaveableConfigFile()', manager)
        self.assertIn('option->readOptionLayer(*entry.second)', manager)
        reload = patches.added_lines(self.patch, RENDER + 'rtx_option.cpp')
        self.assertIn('fullName == "rtx.enableRaytracing"', reload)
        self.assertIn('optionLayer.setKeyRejected(fullName, true)', reload)
        self.assertIn('disableLayerValue(&optionLayer)', reload)
        self.assertNotIn('save(', manager + reload)

    def test_a_batch_change_is_not_a_world_submission(self):
        renderer = patches.rebuilt(RENDER + 'rtx_gmod_raster.cpp')
        switch = renderer.split('void GmodRaster::setActive(', 1)[1].split('\n  }', 1)[0]
        self.assertIn('ctx.m_reportTracedScene = !raster', switch)
        self.assertNotIn('kWorld', switch)
        self.assertIn('(status & kWorld) && active == s_request.load()', renderer)
        context = patches.file_block(self.patch, RENDER + 'rtx_context.cpp')
        self.assertLess(context.index('raytracedThisFrame = true'), context.index('GmodRaster::traced();'))

    def test_source_requires_programmable_world_depth_and_a_valid_projection(self):
        draw = patches.file_block(patches.read(patches.one_patch(268)), 'src/d3d9/d3d9_rtx.cpp')
        selection = draw.split('if (worldDepth) {', 1)[1].split('if (shader) {', 1)[1]
        target, observation = selection.split('frame.programmableWorld = true;')
        for condition in ('depth == nullptr', 'depth->info().extent != color->info().extent',
                          'depth->info().sampleCount != color->info().sampleCount', 'VK_IMAGE_ASPECT_DEPTH_BIT'):
            self.assertIn(condition, target)
        self.assertIn('!batch.reportedSM3', observation)
        header = patches.rebuilt(RENDER + 'rtx_gmod_raster.h')
        self.assertIn('bool programmableWorld = false;', header)
        renderer = patches.rebuilt(RENDER + 'rtx_gmod_raster.cpp')
        render = renderer.split('void GmodRaster::render(', 1)[1].split('\n  }', 1)[0]
        direct, remaining = render.split('if (!frame.temporal && !dlfg && !fsrFg && !water)', 1)
        self.assertIn('decomposeProjection(frame.projection, params)', direct)
        self.assertIn('SourceView view(params, frame.programmableWorld)', direct)
        self.assertEqual(1, render.count('kWorld'))
        self.assertIn('view.submitted ? kWorld : 0', direct)
        invalid = remaining.split('if (!view.validProjection) {', 1)[1].split('return;', 1)[0]
        self.assertIn('s_status.store(status);', invalid)
        self.assertEqual(3, render.count('s_status.store(status | world);'))


if __name__ == '__main__':
    unittest.main()
