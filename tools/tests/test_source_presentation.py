"""How the runtime presents Source, and what a visit leaves of RTX: V-Sync, Reflex, video memory and water."""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import runtime_patch_text as patches
from runtime_patch_unit import run_unit
from test_source_device import hunk_with

DEVICE = 'src/d3d9/d3d9_device.cpp'
SCENE = 'src/d3d9/d3d9_rtx.cpp'
FRAME = 'src/d3d9/d3d9_source_frame.h'
RENDER = 'src/dxvk/rtx_render/'
RASTER = RENDER + 'rtx_gmod_raster.cpp'
SWAPCHAIN = 'src/d3d9/d3d9_swapchain.cpp'
WATER_SHADER = 'src/dxvk/shaders/rtx/pass/gmod_raster/gmod_raster_water.comp.slang'


class SourcePresentationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.raster = patches.rebuilt(RASTER)
        cls.set_active = cls.body('  void GmodRaster::setActive(')
        cls.render = cls.body('  void GmodRaster::render(')

    @classmethod
    def body(cls, head):
        """A function of rtx_gmod_raster.cpp, up to the brace that ends it."""
        text = cls.raster[cls.raster.index(head):]
        return text[:text.index('\n  }\n')]

    def order(self, text, *parts):
        at = -1
        for part in parts:
            found = text.find(part, at + 1)
            self.assertNotEqual(found, -1, f'missing, or out of order: {part}')
            at = found

    def test_generated_frames_of_source_leave_the_vsync_setting_alone(self):
        """The option belongs to RTX. Source's generators present without V-Sync, and it comes back with the next frame."""
        self.assertNotIn('enableVsync', self.raster)
        self.order(hunk_with(SWAPCHAIN, 'GmodRaster::generatesFrames()'), 'metaVr().active()) { presentInterval = 0; }',
                   'if (GmodRaster::generatesFrames()) { presentInterval = 0; }', 'bool vsync  = presentInterval != 0;')
        # Known as Source starts, not from its first scene on, or the swap chain is made twice.
        self.order(self.set_active, 's_generator.store(', 's_generatesFrames.store(raster && ')
        self.order(self.render, 's_generator.store(', 's_generatesFrames.store(dlfg || wantFsrFg);', 'return;')
        guard = hunk_with(RENDER + 'rtx_fork_upscaler_ui.cpp', 'gmod::activeGenerator()')
        self.assertIn('gmod::useGenerator(choice, gmod::Generator::Dlss, DxvkDLFG::enable())', guard)
        self.assertIn('gmod::useGenerator(choice, gmod::Generator::Fsr, DxvkFSRFrameGen::enable())', guard)

    def test_reflex_follows_the_generator_in_source(self):
        """Traced frames were the only ones to apply the mode, and a game that starts in Source has none."""
        self.order(self.render, 's_generator.store(', 'metaReflex().updateMode();', 'return;')

    def test_only_what_rtx_uses_stays_allocated(self):
        release = self.body('    void releaseUpscalers(').split('\n    }\n')[0]
        self.assertIn('dlss.hasFeature() && !keepDlss && !RtxOptions::isDLSSEnabled()', release)
        self.assertIn('fsr.hasContext() && !keepFsr && !RtxOptions::isFSREnabled()', release)
        # The last frame's commands reach the GPU, and the GPU ends them, before anything goes.
        self.order(release, 'if (!dropDlss && !dropFsr) return;', 'ctx.flushCommandList();', '->waitForIdle();',
                   'dlss.release();', 'fsr.release();')
        self.order(self.set_active, 'if (!raster) {', 'releaseUpscalers(ctx);')
        # DLSS Frame Generation runs on its presenter's threads: they end first.
        self.assertIn('if (!DxvkDLFG::enable()) fg.releaseWithPresenter();', self.render)
        presenter = hunk_with(SWAPCHAIN, 'onPresenterReleased()')
        self.order(presenter, 'm_context->isDLFGEnabled();', 'if (!dlfgEnabled) {', 'onPresenterReleased();')
        self.assertIn('m_releaseWithPresenter.exchange(false)', hunk_with(RENDER + 'rtx_dlfg.cpp', 'DxvkDLFG::onPresenterReleased()'))

    def test_source_holds_the_images_that_somebody_reads(self):
        allocate = self.raster[self.raster.index('    bool allocate('):self.raster.index('    Slot& prepare(')]
        self.order(allocate, 'if (!reversedZ) {', 'inverted.reset();', 'if (!upscale) {', 'linear.reset();', 'historyWrite.reset();')
        self.assertIn('const bool reversedZ = (upscale && wantFsr) || fsrFg;', self.render)
        self.assertIn('const bool forwardZ = (upscale && wantDlss) || dlfg;', self.render)
        # An upscaler that neither Source nor RTX uses any more goes after some seconds, one in use stays, and with both off
        # the images go, too.
        self.order(self.render, '(dlss.hasFeature() && !wantDlss && !RtxOptions::isDLSSEnabled()) ||',
                   '(fsr.hasContext() && !wantFsr && !RtxOptions::isFSREnabled());',
                   'state.unusedFrames = unused ? state.unusedFrames + 1 : 0;',
                   'if (state.unusedFrames == State::kReleaseFrames) releaseUpscalers(ctx, wantDlss, wantFsr);',
                   'if (!frame.temporal && !dlfg && !fsrFg && !water) {', 'state.noteIdle();', 'return;')
        idle = self.raster[self.raster.index('    void noteIdle() {'):]
        self.order(idle[:idle.index('\n    }\n')], '++idleFrames < kReleaseFrames) return;', '&historyWrite }) image->reset();',
                   'for (auto& slot : slots) slot = {};')

    def test_splashes_of_the_visit_are_over(self):
        """Foam and rings wait for a traced frame, and none comes in Source. What lay there before goes, too."""
        self.order(self.set_active, 'if (!raster) {', 'metaWater().forgetSplashes();')
        water = patches.rebuilt(RENDER + 'rtx_fork_water.cpp')
        forget = water[water.index('void RtxWater::forgetSplashes()'):]
        forget = forget[:forget.index('\n  }\n')]
        for part in ('water_surface::takeFoam();', 'water_surface::takeDrops();', 'm_newFoam.clear();', 'm_whiteWater.forget();', 'm_drops.clear();'):
            self.assertIn(part, forget)
        # The foam's nodes count as clear then, and are emptied before anything falls into them again.
        foam = patches.rebuilt(RENDER + 'rtx_fork_water_foam.cpp')
        forget = foam[foam.index('void RtxWaterFoam::forget()'):]
        forget = forget[:forget.index('\n  }\n')]
        for part in ('m_newFoam.clear();', 'm_lives.clear();', 'm_isMoving = false;', 'm_isClear = true;', 'm_keptWhitecaps.reset();'):
            self.assertIn(part, forget)
        self.assertIn('} else if (m_isClear) {', foam)

    def test_the_waves_are_uploaded_within_vulkans_limit(self):
        """vkCmdUpdateBuffer takes 65,536 bytes. The lookup alone has as many, and writeToBuffer copies what is larger."""
        self.assertNotIn('updateBuffer(', self.raster)
        self.assertEqual(self.raster.count('ctx.writeToBuffer('), 2)

    def test_the_frames_numbers_and_its_copies(self):
        """The fork's own test, compiled: the size of the copy for refraction in every window, the depth tolerance of later 3D against
        planes of every slope, and which blits are copies of the open scene. It has to notice a tolerance of nothing."""
        self.assertIn('Source frame passed', run_unit('tests/rtx/unit/test_source_frame.cpp', FRAME))
        rebuilt = patches.rebuilt
        try:
            patches.rebuilt = lambda path: rebuilt(path).replace('2.f * output / input : 1.f;', '0.f * output * input : 0.f;')
            with self.assertRaisesRegex(AssertionError, 'sourceDepthSlack'):
                run_unit('tests/rtx/unit/test_source_frame.cpp', FRAME)
        finally:
            patches.rebuilt = rebuilt

    def test_who_uses_a_copy_of_the_screen_gets_the_finished_picture(self):
        """Colour correction, Lua's screen effects and halos paint a copy of the screen back over it. The scene ends before the first use,
        and the copies are made again. A copy alone does not end it: ARC9 makes one before every view model."""
        # Every blit of Source is written down. On the traced side it stays with the copy that ends path tracing.
        self.order(hunk_with(DEVICE, 'm_rtx.NoteRasterBlit('), 'if (m_rtx.IsGmodRaster()) {',
                   'm_rtx.NoteRasterBlit(src, pSourceRect, dst, pDestRect, Filter);',
                   '} else if (m_implicitSwapchain != nullptr && !m_rtx.IsCompositingDone()) {')
        blit = hunk_with(SCENE, 'void D3D9Rtx::NoteRasterBlit(')
        self.order(blit, '!IsRasterSceneOpen()', 'batch.copies.note(screen, from, pTo->GetCommonTexture(),', 'finishRasterScene();')
        # The uses: a halo clears the screen, a tool reads the copy back, bloom draws elsewhere with it, and an effect paints it.
        self.order(hunk_with(DEVICE, '(Flags & D3DCLEAR_TARGET) && m_state.renderTargets[0]'), 'LockDevice();',
                   'm_rtx.NoteRasterUse(m_state.renderTargets[0]->GetCommonTexture());', 'const auto& vp = m_state.viewport;')
        self.order(hunk_with(DEVICE, 'm_rtx.NoteRasterUse(srcTexInfo);'), 'm_rtx.NoteRasterUse(srcTexInfo);',
                   'Flush RTX compositing before reading the back buffer')
        self.order(blit, 'void D3D9Rtx::NoteRasterUse(', 'const bool screen = pTexture == m_parent->m_implicitSwapchain->GetBackBuffer(0)',
                   'if (screen || m_gmodRaster->copies.has(pTexture)) finishRasterScene();')
        self.order(blit, 'bool D3D9Rtx::usesRasterCopy() const {', 'copies.has(target->GetCommonTexture())',
                   'samplesTexture(', 'copies.has(pTexture)')
        self.order(blit, 'bool D3D9Rtx::samplesTexture(', 'm_psShaderMasks.samplerMask | m_parent->m_vsShaderMasks.samplerMask',
                   'm_activeTextures & samplers', 'test(GetCommonTexture(d3d9State().textures[i]))')
        draw = hunk_with(SCENE, 'const bool usesCopy = usesRasterCopy();')
        self.order(draw, 'if (!target || target != ', 'if (usesCopy)', 'finishRasterScene();', 'return;')
        # Whatever else is drawn into the screen belongs to the scene, and the copies before it are old pictures.
        self.order(hunk_with(SCENE, '((!zWrite && ortho) || usesCopy)'), 'finishRasterScene();', 'return;',
                   'if (state.renderStates[D3DRS_COLORWRITEENABLE] & 7) batch.copies.clear();', 'if (!perspective) return;')
        self.order(hunk_with(SCENE, 'batch.copies.repeat('), 'batch.frame = GmodRasterFrame{};', 'batch.copies.repeat(',
                   'm_parent->StretchRect(')

    def test_manual_msaa_keeps_active_water_but_does_not_submit_temporal_frames(self):
        self.order(self.render, 'const bool msaa = frame.color->info().sampleCount != VK_SAMPLE_COUNT_1_BIT;',
                   'profile.needsSingleSample(', 'status |= kNeedsSingleSample;', 'const bool wantDlss = !msaa',
                   'const bool wantFsr = !msaa', 'const bool dlfg = !msaa', 'const bool wantFsrFg = !msaa',
                   'const bool water = state.waterInView(', 'if (!frame.temporal && !dlfg && !fsrFg && !water)',
                   'copyScene(ctx, frame, state.raw.image);', 'if (msaa) {', 'ctx.resolveDepthStencilImage(',
                   'if (water) state.reflectWater(', 'if (!frame.temporal && water) RtxContext::blitImageHelper(')
        self.assertIn('ctx.resolveImage(dest, frame.color, area, VK_FORMAT_UNDEFINED);', self.raster)
        self.order(hunk_with(SCENE, 'const bool singleSample = batch.frame.color'),
                   'singleSample =', 'std::move(batch.frame)', 'if (singleSample && GmodRaster::generatesFrames())')

    def test_the_frame_generator_gets_the_screen_effects(self):
        """FSR shows the last frame once more wherever its picture without the interface differs from the screen, and colour correction
        changes every pixel. Which draws are effects runs in the fork's test_source_frame."""
        self.order(hunk_with(SCENE, 'batch.effects.begin();'),
                   'const bool singleSample = batch.frame.color->info().sampleCount == VK_SAMPLE_COUNT_1_BIT;',
                   'frame = std::move(batch.frame)', 'batch.frame = GmodRasterFrame{};',
                   'if (singleSample && GmodRaster::generatesFrames()) {', 'batch.effects.begin();', 'batch.copies.repeat(')
        # From the draw that ends the scene on, until the interface, a cleared screen or the end of the frame.
        added = patches.live_added_lines()[SCENE]
        for line in ('    if (batch.finished) noteRasterEffect();', '        noteRasterEffect();', '      noteRasterEffect();'):
            self.assertEqual(added[line], 1, line)
        self.order(hunk_with(SCENE, '        noteRasterEffect();'), 'if (usesCopy) {', 'finishRasterScene();', 'noteRasterEffect();', 'return;')
        self.assertIn('if (batch.effects.active()) {\n      if (from == screen || batch.effects.has(from)) batch.effects.add(pTo->GetCommonTexture());', hunk_with(SCENE, 'batch.effects.add('))
        self.order(hunk_with(SCENE, 'if (screen && m_gmodRaster->effects.active()) endRasterEffects();'), 'const bool screen = pTexture ==',
                   'if (screen && m_gmodRaster->effects.active()) endRasterEffects();', 'finishRasterScene();')
        self.order(hunk_with(SCENE, 'if (m_gmodRaster && m_gmodRaster->effects.active()) endRasterEffects();'),
                   'if (m_gmodRaster) finishRasterScene();', 'm_gmodRaster->effects.active()) endRasterEffects();')
        # The game measures its brightness with draws that write no colour: those are neither an effect nor the interface.
        self.order(hunk_with(SCENE, 'void D3D9Rtx::noteRasterEffect() {'), 'void D3D9Rtx::noteRasterEffect() {',
                   '!(state.renderStates[D3DRS_COLORWRITEENABLE] & 7)) return;', 'effects.draw(', 'endRasterEffects();',
                   'if (m_gmodRaster->effects.end()) {', 'pass->repaint(')
        repaint = self.body('  void GmodRaster::repaint(')
        self.order(repaint, 'handoff.has(ctx.getDevice()->getCurrentFrameId())', 'blitImageHelper(&ctx, color, hudless,',
                   'metaFSRFrameGen().copyHudless(ctx, color);')

    def test_a_read_before_the_scene_does_not_settle_the_later_ones(self):
        """A scope that copies the screen before the first draw used to count as the frame's end, and every later read got the raw picture."""
        done = hunk_with('src/d3d9/d3d9_rtx.h', '!IsRasterSceneOpen();')
        self.order(done, 'bool IsCompositingDone() const {', 'return m_rtxInjectTriggered && !IsRasterSceneOpen();')
        self.order(hunk_with(SCENE, 'bool D3D9Rtx::IsRasterSceneOpen() const {'), 'bool D3D9Rtx::IsRasterSceneOpen() const {',
                   '!m_gmodRaster->finished && m_gmodRaster->frame.color != nullptr;')
        self.order(hunk_with(SCENE, 'if (m_gmodRaster) finishRasterScene();'), 'void D3D9Rtx::FlushCompositing(',
                   'if (m_gmodRaster) finishRasterScene();', 'if (m_rtxInjectTriggered)', 'return;')

    def test_3d_over_the_finished_picture_meets_its_depth(self):
        """The upscaler's offset is in the scene's depth, and a halo draws its prop again. The interface is not tested against the depth
        and keeps its pipelines."""
        self.order(hunk_with(SCENE, 'sourceDepthSlack('), 'if (batch.frame.temporal) {', 'SetRasterDepthSlack(sourceDepthSlack(',
                   'pass->render(')
        # None at a frame's start, nor after the switch back to RTX.
        self.assertEqual(patches.live_added_lines()[SCENE]['      m_parent->SetRasterDepthSlack(0.f);'], 2)
        self.assertIn('(m_rasterDepthSlack != 0.0f && m_state.renderStates[D3DRS_ZENABLE])', hunk_with('src/d3d9/d3d9_device.h', 'm_rasterDepthSlack != 0.0f &&'))
        self.order(hunk_with(DEVICE, 'biases.depthBiasSlope    -= m_rasterDepthSlack;'), 'if (m_rasterDepthSlack != 0.0f) {',
                   'biases.depthBiasSlope    -= m_rasterDepthSlack;', 'EmitCs([')
        # A scene smaller than the screen: its depth is stretched where the driver can write the format.
        self.order(self.render, 'ctx.copyImage(state.depthCopy.image, ', 'if (frame.temporal && frame.input != output && state.stretchesDepth) {',
                   'ctx.blitImage(frame.depth, {}, state.depthCopy.image, {}, region, VK_FILTER_NEAREST);')

    def test_no_power_of_a_negative_number(self):
        shader = patches.rebuilt(WATER_SHADER)
        bases = re.findall(r'\bpow\((.*?), [\d.]+\)', shader)
        self.assertGreaterEqual(len(bases), 4, bases)
        for base in bases:
            self.assertRegex(base, r'^(saturate\(.*\)|1 - saturate\(.*\)|gloss|1\.0 - cosine)$')
        for name in ('gloss', 'cosine'):
            self.assertRegex(shader, rf'float {name} = saturate\(')


if __name__ == '__main__':
    unittest.main()
