"""FSR 3 frame generation by FidelityFX's rules for threads, queues and swap chains (runtime patch 0149, ADR 0452)."""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import runtime_patch_text as patches

REPO = Path(__file__).resolve().parents[2]
SOURCE = 'src/dxvk/rtx_render/rtx_fork_fsr_framegen.cpp'
UPSCALER = 'src/dxvk/rtx_render/rtx_fork_fsr.cpp'
SWAPCHAIN = 'src/d3d9/d3d9_swapchain.cpp'
DEVICE = 'src/dxvk/dxvk_device.cpp'
HINT = REPO / 'companion/nativeloader/lua/autorun/client/nativeloader_upscaling_hint.lua'


class FsrFrameGenerationTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.patch = patches.read(patches.one_patch(149))
        cls.source = patches.added_lines(cls.patch, SOURCE)

    def order(self, text, *parts):
        at = -1
        for part in parts:
            found = text.find(part, at + 1)
            self.assertNotEqual(found, -1, f'missing, or out of order: {part}')
            at = found

    def test_a_frame_is_prepared_under_the_submission_lock(self):
        """Taking the lock waits for the last present; holding it keeps every queue still while FidelityFX idles them."""
        hook = self.source[self.source.index('// FidelityFX\'s contexts are not thread safe, and presenting uses both'):]
        self.order(hook, 'device->lockSubmission();', 'device->unlockSubmission();')
        # The copy records commands and may allocate, so it does not belong under the lock.
        self.assertLess(self.source.index('fsrFrameGen.copyHudless(ctx, hudLessBackBuffer)'), self.source.index(hook[:40]))

    def test_an_idle_device_has_idle_presenter_threads(self):
        self.assertIn('fork_hooks::idleFsrPresents();', patches.added_lines(self.patch, DEVICE))
        self.order(self.source, 'void idleFsrPresents()', 'presenting->stopPresenterThreads();')
        # Its presents count as done before they are made: only switching interpolation off joins the threads.
        self.order(self.source, 'void DxvkFSRFrameGen::stopPresenterThreads()',
                   'configureFrameGeneration(m_swapchain, m_frameId, false);')
        self.order(self.source, 'g_fsrPresenting = this;', 'g_fsrPresenting = nullptr;')

    def test_recorded_work_is_submitted_before_the_contexts_go(self):
        added = patches.added_lines(self.patch, SWAPCHAIN)
        self.assertEqual(added.count('m_parent->Flush();'), 2, 'a new size and a new presenter')
        self.order(added, 'if (m_fsrfgPresenter != nullptr) {', 'm_parent->Flush();', 'm_parent->SynchronizeCsThread();')
        self.order(self.source, 'm_device->waitForIdle();', 'm_device->lockSubmission();',
                   'if (fsrFrameGen.isSwapchainContextCreated()) {', 'm_swapchain = VK_NULL_HANDLE;',
                   'm_device->unlockSubmission();', 'if (m_swapchain == VK_NULL_HANDLE) {', 'destroySwapchain();')

    def test_a_failed_present_never_keeps_the_swap_chain(self):
        self.order(self.source, 'game.frameWithoutImage', 'presentResult = VK_ERROR_OUT_OF_DATE_KHR;',
                   'm_acquireStatus = presentResult;')
        self.order(self.source, 'const bool usable = m_acquireStatus == VK_SUCCESS', 'if (usable &&')

    def test_the_sdks_missing_present_signal(self):
        """The submission without commands that signals two semaphores gets the third, with the second one's value."""
        self.order(self.source, 'static VkResult submitToGameQueue(', 'pSubmits->commandBufferCount == 0',
                   'pSubmits->waitSemaphoreCount == 1 && pSubmits->signalSemaphoreCount == 0',
                   'game.presentSemaphore = pSubmits->pWaitSemaphores[0];', 'pSubmits->signalSemaphoreCount == 2',
                   'timeline->pSignalSemaphoreValues[1], timeline->pSignalSemaphoreValues[1]',
                   'createSwapChainDesc.gameQueue.submitFunc = submitToGameQueue;')

    def test_the_inputs_are_described_as_they_are(self):
        """The depth is an R32 colour image: as a depth target FidelityFX made D32 views of it, in both features."""
        for path in (SOURCE, UPSCALER):
            self.assertIn('FFX_API_RESOURCE_USAGE_DEPTHTARGET', patches.removed_lines(self.patch, path), path)
            self.assertNotIn('FFX_API_RESOURCE_USAGE_DEPTHTARGET', patches.added_lines(self.patch, path), path)
        self.order(self.source, 'view->imageInfo().layout == VK_IMAGE_LAYOUT_GENERAL', 'FFX_API_RESOURCE_STATE_GENERIC_READ')
        self.assertIn('m_fsrfgPresenter->imageLayout()', patches.added_lines(self.patch, SWAPCHAIN))

    def test_the_picture_has_the_contexts_size_and_format(self):
        self.assertIn('fsrFrameGen.setFrameGenerationPresentColorSource(hudLessBackBuffer);',
                      patches.removed_lines(self.patch, SOURCE))
        self.order(self.source, 'Rc<DxvkImage> DxvkFSRFrameGen::copyHudless(', 'info.format      = kFrameGenColorFormat;',
                   'info.extent      = { m_displaySize.x, m_displaySize.y, 1 };', 'RtxContext::blitImageHelper(&ctx, source, m_hudless,')

    def test_no_later_patch_drops_them(self):
        live = patches.live_added_lines()
        for path, lines in {
                SOURCE: ('device->lockSubmission();', 'createSwapChainDesc.gameQueue.submitFunc = submitToGameQueue;',
                         'const bool usable = m_acquireStatus == VK_SUCCESS || m_acquireStatus == VK_SUBOPTIMAL_KHR ||'),
                DEVICE: ('fork_hooks::idleFsrPresents();',), SWAPCHAIN: ('m_parent->Flush();',)}.items():
            for line in lines:
                self.assertTrue(any(line == kept.strip() for kept in live[path]), f'{path}: {line}')

    def test_nothing_switches_it_off_under_wine(self):
        """It was measured working with Proton 11 (docs/handover/proton-report.md)."""
        self.assertIn('winevulkan detected, disabling FSR FG', patches.removed_lines(self.patch, SOURCE))
        self.assertNotIn('winevulkan', self.source)

    def test_the_advice_waits_for_a_players_confirmation(self):
        """The start-up hint told RTX 20 and 30 owners to choose FSR 3, the card and setting of GitHub issue 49."""
        text = HINT.read_text(encoding='utf-8')
        self.assertRegex(text, re.compile(r'^local FSR_ADVICE = false$', re.M))
        self.assertIn('local fsrfg = FSR_ADVICE and state.fsr_frame_generation_supported == true', text)


if __name__ == '__main__':
    unittest.main()
