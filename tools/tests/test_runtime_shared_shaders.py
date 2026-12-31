"""Shaders with the same SPIR-V are stored once in d3d9.dll (runtime patch 0151, ADR 0456)."""
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import runtime_patch_text as patches  # noqa: E402

WRITER = 'scripts-common/shader_xxd.py'
COMPILER = 'scripts-common/compile_shaders.py'
UNIT_TEST = 'tests/rtx/unit/test_shader_header_sharing.cpp'


class SharedShaderTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.patch = patches.read(patches.one_patch(151))

    def test_an_array_is_named_after_its_contents(self):
        added = patches.added_lines(self.patch, WRITER)
        self.assertIn('hashlib.sha256(data).hexdigest()', added)
        # Inline: the linker merges the copies of several files. Guarded: one file may include the contents twice.
        self.assertIn('inline const uint32_t {shared_name}[]', added)
        self.assertIn('#ifndef {shared_name.upper()}', added)
        # The shader's own name still is an array: sizeof(code), code and #code give what they gave.
        self.assertIn('static constexpr const auto& {array_name} = {shared_name};', added)

    def test_a_changed_writer_writes_every_header_again(self):
        self.assertIn("'shader_xxd.py'", patches.added_lines(self.patch, COMPILER))

    def test_the_forks_own_test_is_there(self):
        self.assertIn('int main', patches.rebuilt(UNIT_TEST))

    def test_no_later_patch_drops_it(self):
        live = patches.live_added_lines()
        # Since patch 0264 the numbers are 32 or 64 bits long (ADR 0750); the array's name still comes from the shader.
        self.assertTrue(any('_t {shared_name}[]' in line for line in live[WRITER]))
        self.assertIn('f"spirv_packed_{digest}"', patches.added_lines(patches.read(patches.one_patch(264)), WRITER))


if __name__ == '__main__':
    unittest.main()
