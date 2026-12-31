"""The neural radiance cache stays over a camera cut, and its networks are counted (runtime patch 0153, ADR 0461). Its buffers
live as long as the frames that use them (0263, ADR 0731)."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import runtime_patch_text as patches  # noqa: E402

RULES = 'src/dxvk/rtx_render/rtx_fork_nrc_reset.h'
CACHE = 'src/dxvk/rtx_render/rtx_neural_radiance_cache.cpp'
CONTEXT = 'src/dxvk/rtx_render/rtx_nrc_context.cpp'
FRAME = 'src/dxvk/rtx_render/rtx_context.cpp'
UNIT_TEST = 'tests/rtx/unit/test_nrc_reset.cpp'


class RadianceCacheTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.patch = patches.read(patches.one_patch(153))

    def test_a_jump_of_the_view_alone_keeps_the_cache(self):
        frame = patches.added_lines(self.patch, FRAME)
        # The view's own reset comes last, so that the other reasons are known by then.
        self.assertIn('setOnlyTheViewJumped(viewJumped && !m_resetHistory);', frame)
        cache = patches.added_lines(self.patch, CACHE)
        self.assertIn('(frameBeginCtx.resetHistory && !keepsCache)', cache)
        self.assertIn('frameBeginCtx.isCameraCut && !keepsCache', cache)
        # A cleared scene, as for a new map, starts it anew.
        self.assertIn('scene == m_sceneOfCache', cache)

    def test_the_box_moves_in_the_shader_constants(self):
        cache = patches.added_lines(self.patch, CACHE)
        # The library's box stays round the origin, but for the step of one unit that takes a new network.
        self.assertIn('nrc_float3{ m_libraryBoxCentre - m_libraryBox.x, -m_libraryBox.y, -m_libraryBox.z };', cache)
        self.assertIn('nrc_float3{ m_libraryBoxCentre + m_libraryBox.x, m_libraryBox.y, m_libraryBox.z };', cache)
        # What the cache holds lies in the box before, so a moved box starts it anew.
        self.assertIn('m_nrcCtxSettings->requestReset = true;', cache)
        self.assertIn('offset.x = fork_nrc::offsetForBox(offset.x, scale.x, boxCentre.x, m_libraryBoxCentre);', cache)
        for axis in 'yz':
            self.assertIn(f'offset.{axis} = fork_nrc::offsetForBox(offset.{axis}, scale.{axis}, boxCentre.{axis});', cache)
        self.assertIn('static_assert(std::is_same_v<NrcEncodedPosition, nrc_float3>', cache)

    def test_the_networks_held_are_bounded(self):
        cache = patches.added_lines(self.patch, CACHE)
        self.assertIn('if (m_nrcCtxSettings->requestReset && m_networks.mayReplace()) {', cache)
        self.assertIn('settingsOfNetwork != *m_settingsOfNetwork;', cache)
        self.assertIn('m_networks.nextFrame(isReplaced);', cache)
        self.assertIn('static constexpr size_t kMostHeld = 2;', patches.added_lines(self.patch, RULES))

    def test_a_start_learns_from_whole_paths(self):
        cache = patches.added_lines(self.patch, CACHE)
        self.assertIn('proportionUnbiased = m_start.shareOfWholePaths(', cache)
        self.assertIn('terminationHeuristicThreshold = m_start.terminationThreshold(', cache)

    def test_the_forks_own_test_is_there(self):
        self.assertIn('int main', patches.rebuilt(UNIT_TEST))

    def test_no_later_patch_drops_it(self):
        live = patches.live_added_lines()
        self.assertTrue(any('keepsCacheOverViewJump(*ctx)' in line for line in live[CACHE]))
        self.assertTrue(any('m_networks.mayReplace()' in line for line in live[CACHE]))
        self.assertTrue(any('m_start.shareOfWholePaths(' in line for line in live[CACHE]))
        self.assertTrue(any('fork_nrc::offsetForBox(offset.x' in line for line in live[CACHE]))
        self.assertTrue(any('inline float offsetForBox' in line for line in live[RULES]))

    def test_the_buffers_live_as_long_as_the_frames_that_use_them(self):
        # The library writes the addresses of its buffers into the command list by itself. Without the line before each of its
        # calls a buffer of another size, as with another graphics preset, frees the old one under the frames still under way.
        block = patches.file_block(patches.read(patches.one_patch(263)), CONTEXT)
        for call in ('BeginFrame', 'QueryAndTrain', 'Resolve'):
            self.assertRegex(block, r'\n\+ +keepBuffersForFrame\(ctx\);[^\n]*\n +nrc::Status status = m_nrcContext->%s\(' % call)
        live = patches.live_added_lines()[CONTEXT]
        for code, times in (('keepBuffersForFrame(ctx);', 3), ('trackResource<DxvkAccess::Write>(buffer);', 1)):
            self.assertEqual(sum(count for line, count in live.items() if code in line), times, code)


if __name__ == '__main__':
    unittest.main()
