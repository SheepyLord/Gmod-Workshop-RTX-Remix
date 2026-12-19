"""The RCAS pass's texture and sampler as its layout declares them (runtime patch 0142, GitHub issue 45, ADR 0428)."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import runtime_patch_text as patches  # noqa: E402

SHADER = 'src/dxvk/shaders/rtx/pass/post_fx/fork_rcas.comp.slang'


class RcasBindingTests(unittest.TestCase):
    def setUp(self):
        self.patch = patches.read(patches.one_patch(142))

    def test_a_texture_and_a_sampler_of_their_own(self):
        # rtx_fork_rcas.cpp's layout: TEXTURE2D(RCAS_INPUT), RW_TEXTURE2D(RCAS_OUTPUT), SAMPLER(RCAS_LINEAR_SAMPLER).
        added = patches.added_lines(self.patch, SHADER)
        self.assertIn('[[vk::binding(RCAS_INPUT)]]\nTexture2D<float4> InColorTexture;', added)
        self.assertIn('+[[vk::binding(RCAS_OUTPUT)]]\n RWTexture2D<float4> OutColorTexture;',
                      patches.file_block(self.patch, SHADER))
        self.assertIn('[[vk::binding(RCAS_LINEAR_SAMPLER)]]\nSamplerState LinearSampler;', added)
        self.assertIn('return InColorTexture.SampleLevel(LinearSampler, clamp(uv, uvMin, uvMax), 0.0f);', added)

    def test_the_combined_sampler_is_gone(self):
        # A combined Sampler2D at the layout's sampled image: AMD's driver refused the pipeline.
        removed = patches.removed_lines(self.patch, SHADER)
        self.assertIn('Sampler2D<float4> InColorSampler;', removed)
        self.assertIn('return InColorSampler.SampleLevel(clamp(uv, uvMin, uvMax), 0.0f);', removed)
        # No later patch declares one again.
        live = patches.live_added_lines().get(SHADER, {})
        self.assertFalse([line for line, count in live.items() if count > 0 and line.lstrip().startswith('Sampler2D')])

    def test_only_the_shader_changes(self):
        self.assertEqual(list(patches.file_blocks(self.patch)), [SHADER])


if __name__ == '__main__':
    unittest.main()
