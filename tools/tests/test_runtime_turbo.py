"""What the performance round of 2026-12-23 must keep in the renderer (runtime patches 0154-0162, ADRs 0518, 0522-0527)."""
from pathlib import Path
import re
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import runtime_patch_text as patches  # noqa: E402

RENDER = 'src/dxvk/rtx_render/'
OPTIONS = RENDER + 'rtx_options.h'


def added(number, path):
    return patches.added_lines(patches.read(patches.one_patch(number)), path)


class TurboTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.live = patches.live_added_lines()

    def lives(self, path, *texts):
        for text in texts:
            self.assertTrue(any(text in line for line in self.live[path]), f'{path}: {text}')

    def test_the_options_and_their_defaults(self):
        """What a player gets without touching anything; the list of options says the same."""
        listed = {}
        for number in range(154, 163):
            patch = patches.read(patches.one_patch(number))
            if 'RtxOptions.md' not in patches.file_blocks(patch):
                continue
            for line in patches.added_lines(patch, 'RtxOptions.md').splitlines():
                cells = line.split('|')
                if len(cells) > 4:
                    listed[cells[1].strip()] = cells[3].strip()
        for name, value in {
                'rtx.raiseFrameThreads': 'True', 'rtx.uploadGeometryAsync': 'True', 'rtx.trackRotatingVertexBuffers': 'True',
                'rtx.opacityMicromap.bindToChangingGeometry': 'False',
                'rtx.opacityMicromap.building.perTriangleLevels': 'True',
                'rtx.opacityMicromap.building.texelsPerMicroTriangle': '1',
                'rtx.texturemanager.useTransferQueue': 'True', 'rtx.texturemanager.hashBeforeFirstDraw': 'True',
                'rtx.texturemanager.uploadBeforeFirstDraw': 'True', 'rtx.texturemanager.prefetchReplacements': 'True',
                'rtx.bakeShaderOptions': 'True', 'rtx.overlapPasses': '2147483647', 'rtx.profiler.gpu.window': '0',
                'rtx.atmosphere.starMapReadInBackground': 'True',
                'd3d9.managedTextureIdleKeepMiB': '0',
                'd3d9.packManagedHostCopySeconds': '20 for GMod, 0 otherwise'}.items():
            self.assertEqual(listed.get(name), value, name)

    def test_a_shared_summary_is_ready_only_when_it_is_written(self):
        text = patches.rebuilt('src/d3d9/d3d9_geometry_job.h')
        body = text[text.index('void store(const IndexSummary& summary)'):]
        self.assertLess(body.index('m_summary = summary;'),
                        body.index('m_state.store(State::Ready, std::memory_order_release);'))

    def test_copies_ahead_of_the_frame_need_a_queue_of_their_own(self):
        text = added(156, RENDER + 'rtx_geometry_utils.cpp')
        self.assertIn('uploadGeometryAsync() && ctx->getDevice()->hasDedicatedTransferQueue()', text)
        # What the GPU itself is about to write is never copied ahead of that write.
        self.assertIn('!input.indexBuffer.isPendingGpuWrite()', text)

    def test_large_cards_keep_idle_copies_packed(self):
        self.lives('src/d3d9/d3d9_managed_memory.h', 'inline bool packsReleasedCopies(uint64_t vramBytes)')
        self.lives('src/d3d9/d3d9_device.cpp', 'managed_memory::packsReleasedCopies(vram)')

    def test_moving_objects_take_no_micromap(self):
        """A micromap on an object that changes every frame makes its acceleration structure anew each time."""
        live = [line for path, lines in self.live.items() if path.startswith(RENDER) for line in lines]
        self.assertTrue(any('sourceBuffers.rotates() && !OpacityMicromapOptions::bindToChangingGeometry()' in line
                            for line in live))

    def test_a_merged_structure_is_restored_only_for_its_own_instances(self):
        self.lives(RENDER + 'rtx_accel_manager.cpp', 'if (cached.instances[i]->getMergedBucketId() != cached.id) {')

    def test_shaders_with_options_built_in_are_for_nvidia_and_have_a_way_back(self):
        text = patches.rebuilt(RENDER + 'rtx_fork_baked_shaders.h')
        self.assertIn('return m_isNvidia && bakeShaderOptions();', text)

    def test_what_changed_the_picture_stays_out(self):
        """Tried in the round and taken out: each lost pixels (docs/handover/turbo-report.md)."""
        subjects = [re.search(r'^Subject: (.*(?:\n .*)*)', patches.read(patches.one_patch(n)), re.M)[1] for n in range(154, 163)]
        text = '\n'.join(patches.read(patches.one_patch(n)) for n in range(154, 163))
        self.assertEqual(len(subjects), 9)
        for idea in ('Skip the decal pass', 'Skip secondary light visibility queries', 'Use one opacity evaluation for shadow rays'):
            self.assertNotIn(idea, text)

    def test_the_forks_own_tests_are_there(self):
        build = '\n'.join(self.live['tests/rtx/unit/meson.build'])
        for name in ('test_async_copy', 'test_background_read', 'test_draw_lookup_caches', 'test_geometry_job',
                     'test_memory_reclaim', 'test_packed_copy', 'test_omm_triangle_layout', 'test_omm_triangle_levels_gpu',
                     'test_rotating_object_match', 'test_run_together', 'test_shader_options', 'test_spare_blocks',
                     'test_texture_prefetch', 'test_texture_transfer_strips'):
            self.assertIn(f"'{name}'", build)


if __name__ == '__main__':
    unittest.main()
