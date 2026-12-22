"""The runtime build's check of every managed shader's bindings against its C++ layout (GitHub issue 45, ADR 0428)."""
from pathlib import Path
import io
import contextlib
import struct
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import runtime_shader_bindings as rsb  # noqa: E402

SCRATCH = Path(__file__).resolve().parents[2] / 'out' / 'tmp'  # AGENTS.md rule 9, whatever TEMP says
SCRATCH.mkdir(parents=True, exist_ok=True)

# The binding macros as rtx_shader_manager.h writes them (one per kind the tests use), and the two macros whose own
# definitions name a class and a code that are no shader.
MANAGER = """
#define SHADER_SOURCE(className, stage, code) \\
public: \\
  static const char* getName() { return #code; }
#define GET_SHADER_VARIANT(stage, className, code) \\
  ShaderManager::getInstance()->getShaderVariant<className>(stage, sizeof(code), code, #code)
#define ACCELERATION_STRUCTURE(binding)     { binding, VK_DESCRIPTOR_TYPE_ACCELERATION_STRUCTURE_KHR },
#define STRUCTURED_BUFFER(binding)          { binding, VK_DESCRIPTOR_TYPE_STORAGE_BUFFER },
#define CONSTANT_BUFFER(binding)            { binding, VK_DESCRIPTOR_TYPE_UNIFORM_BUFFER },
#define RW_TEXTURE2D(binding)               { binding, VK_DESCRIPTOR_TYPE_STORAGE_IMAGE, VK_IMAGE_VIEW_TYPE_2D, VK_ACCESS_SHADER_WRITE_BIT },
#define SAMPLER2D(binding)                  { binding, VK_DESCRIPTOR_TYPE_COMBINED_IMAGE_SAMPLER, VK_IMAGE_VIEW_TYPE_2D },
#define SAMPLER(binding)                    { binding, VK_DESCRIPTOR_TYPE_SAMPLER },
#define TEXTURE2D(binding)                  { binding, VK_DESCRIPTOR_TYPE_SAMPLED_IMAGE, VK_IMAGE_VIEW_TYPE_2D },
"""

BINDINGS = """
#define PASS_INPUT          0
#define PASS_OUTPUT         (PASS_INPUT + 1)
#define PASS_LINEAR_SAMPLER 2
#define PASS_CONSTANTS      0x3u
#define PASS_COMMON \\
  STRUCTURED_BUFFER(PASS_CONSTANTS + 1)
"""

# The RCAS pass of runtime patches 0001-0141: a TEXTURE2D and a SAMPLER in the layout.
PASS = """
namespace dxvk {
  namespace {
    class PassShader : public ManagedShader {
      SHADER_SOURCE(PassShader, VK_SHADER_STAGE_COMPUTE_BIT, test_pass)
      BEGIN_PARAMETER()
        TEXTURE2D(PASS_INPUT)          // the input colour
        RW_TEXTURE2D(PASS_OUTPUT)
        SAMPLER(PASS_LINEAR_SAMPLER)
        CONSTANT_BUFFER(PASS_CONSTANTS)
        PASS_COMMON
      END_PARAMETER()
    };
  }
}
"""

SPIRV_KINDS = {
    'SAMPLED_IMAGE': 1, 'STORAGE_IMAGE': 2, 'COMBINED_IMAGE_SAMPLER': 3, 'SAMPLER': 4,
    'UNIFORM_BUFFER': 5, 'STORAGE_BUFFER': 6, 'ACCELERATION_STRUCTURE': 7, 'UNIFORM_TEXEL_BUFFER': 8,
}


def instruction(op, *operands):
    return [(len(operands) + 1) << 16 | op, *operands]


def string_words(text):
    raw = text.encode() + b'\0'
    raw += b'\0' * (-len(raw) % 4)
    return list(struct.unpack(f'<{len(raw) // 4}I', raw))


def module(bindings, descriptor_set=0):
    """A SPIR-V module that declares (binding, kind, name[, set]) resources, as Slang emits them."""
    words, next_id = [], [1]

    def new_id():
        next_id[0] += 1
        return next_id[0] - 1

    float_type = new_id()
    words += instruction(22, float_type, 32)  # OpTypeFloat
    for entry in bindings:
        binding, kind, name = entry[:3]
        resource_set = entry[3] if len(entry) > 3 else descriptor_set
        storage = 0  # UniformConstant
        if kind in ('SAMPLED_IMAGE', 'STORAGE_IMAGE', 'COMBINED_IMAGE_SAMPLER', 'UNIFORM_TEXEL_BUFFER'):
            image = new_id()
            dim = 5 if kind == 'UNIFORM_TEXEL_BUFFER' else 1
            words += instruction(25, image, float_type, dim, 0, 0, 0, 2 if kind == 'STORAGE_IMAGE' else 1, 0)
            pointee = image
            if kind == 'COMBINED_IMAGE_SAMPLER':
                pointee = new_id()
                words += instruction(27, pointee, image)  # OpTypeSampledImage
        elif kind == 'SAMPLER':
            pointee = new_id()
            words += instruction(26, pointee)
        elif kind == 'ACCELERATION_STRUCTURE':
            pointee = new_id()
            words += instruction(5341, pointee)
        else:  # a block of one float
            pointee = new_id()
            words += instruction(30, pointee, float_type)
            words += instruction(71, pointee, 2)  # Block
            storage = 12 if kind == 'STORAGE_BUFFER' else 2  # StorageBuffer, Uniform
        pointer, variable = new_id(), new_id()
        words += instruction(32, pointer, storage, pointee)
        words += instruction(59, pointer, variable, storage)
        words += instruction(5, variable, *string_words(name))  # OpName
        words += instruction(71, variable, 33, binding)  # Binding
        words += instruction(71, variable, 34, resource_set)  # DescriptorSet
    header = [0x07230203, 0x00010600, 0, next_id[0], 0]
    return struct.pack(f'<{len(header) + len(words)}I', *header, *words)


class Tree:
    """A runtime source tree with a build folder, in a temporary directory."""

    def __init__(self, root: Path):
        self.root = root
        self.write('src/dxvk/rtx_render/rtx_shader_manager.h', MANAGER)
        self.write('src/dxvk/shaders/rtx/pass/test_pass.h', BINDINGS)
        self.write('src/dxvk/rtx_render/rtx_test_pass.cpp', PASS)

    def write(self, relative, text):
        path = self.root / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding='utf-8')

    def shader(self, code, bindings, descriptor_set=0):
        path = self.root / '_CompRelease_x64/src/dxvk/rtx_shaders' / f'{code}.spv'
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(module(bindings, descriptor_set))


FIXED = [(0, 'SAMPLED_IMAGE', 'InColorTexture'), (1, 'STORAGE_IMAGE', 'OutColorTexture'), (2, 'SAMPLER', 'LinearSampler'),
         (3, 'UNIFORM_BUFFER', 'cb'), (4, 'STORAGE_BUFFER', 'common')]


class SpirvTests(unittest.TestCase):
    def test_each_kind_of_binding_is_read(self):
        declared = [(n, kind, kind.lower()) for kind, n in SPIRV_KINDS.items()]
        found = rsb.spirv_bindings(module(declared))
        self.assertEqual([(b.binding, b.kind, b.name) for b in found], sorted(declared))

    def test_the_descriptor_set_is_read(self):
        self.assertEqual(rsb.spirv_bindings(module([(5, 'SAMPLER', 's')], descriptor_set=1))[0].set, 1)

    def test_not_spirv_is_refused(self):
        with self.assertRaises(ValueError):
            rsb.spirv_bindings(b'\x00' * 24)


class ExpressionTests(unittest.TestCase):
    DEFINES = {'A': '2', 'B': '(A + 1)', 'C': 'B << 2', 'LOOP': 'LOOP', 'F': 'foo(1)'}

    def test_numbers_names_and_operators(self):
        self.assertEqual(rsb.evaluate('7', self.DEFINES), 7)
        self.assertEqual(rsb.evaluate('0x10u', self.DEFINES), 16)
        self.assertEqual(rsb.evaluate('C - 1', self.DEFINES), 11)
        self.assertEqual(rsb.evaluate('B * 2 | 1', self.DEFINES), 7)

    def test_what_is_not_an_integer_is_refused(self):
        for expression in ('MISSING', 'LOOP', 'F', '"text"', '__import__("os")'):
            with self.assertRaises(ValueError, msg=expression):
                rsb.evaluate(expression, self.DEFINES)


class CheckTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory(dir=SCRATCH)
        self.tree = Tree(Path(self.temp.name))

    def tearDown(self):
        self.temp.cleanup()

    def run_main(self):
        output = io.StringIO()
        with contextlib.redirect_stdout(output), contextlib.redirect_stderr(output):
            code = rsb.main(['--tree', str(self.tree.root)])
        return code, output.getvalue()

    def test_the_rcas_mismatch_is_found(self):
        # Patches 0001-0141's fork_rcas: a combined Sampler2D at the layout's TEXTURE2D.
        self.tree.shader('test_pass', [(0, 'COMBINED_IMAGE_SAMPLER', 'InColorSampler'),
                                       (1, 'STORAGE_IMAGE', 'OutColorTexture')])
        problems, checked, _ = rsb.check(self.tree.root)
        self.assertEqual(checked, 1)
        self.assertEqual(len(problems), 1)
        self.assertIn('binding 0 is SAMPLED_IMAGE in the layout (TEXTURE2D(PASS_INPUT))', problems[0])
        self.assertIn('COMBINED_IMAGE_SAMPLER in the shader (InColorSampler)', problems[0])
        code, output = self.run_main()
        self.assertEqual(code, 1)
        self.assertIn('MISMATCH test_pass (PassShader, rtx_test_pass.cpp)', output)

    def test_a_shader_that_matches_passes(self):
        # Patch 0142's fork_rcas; the layout's names, expressions and binding lists are read.
        self.tree.shader('test_pass', FIXED)
        self.assertEqual(rsb.check(self.tree.root)[:2], ([], 1))
        code, output = self.run_main()
        self.assertEqual(code, 0, output)
        self.assertIn('1 shader declarations checked, 0 mismatches', output)

    def test_a_binding_the_layout_leaves_out_is_found(self):
        self.tree.shader('test_pass', FIXED + [(9, 'STORAGE_IMAGE', 'Extra')])
        problems = rsb.check(self.tree.root)[0]
        self.assertEqual(len(problems), 1)
        self.assertIn('binds STORAGE_IMAGE Extra at 9, which the layout leaves out', problems[0])

    def test_bindless_sets_are_not_the_pass_layout(self):
        # Sets 1 and up are the runtime's global bindless layout, which no pass lists.
        self.tree.shader('test_pass', FIXED + [(0, 'COMBINED_IMAGE_SAMPLER', 'Textures', 1),
                                               (9, 'STORAGE_BUFFER', 'Buffers', 2)])
        self.assertEqual(rsb.check(self.tree.root)[:2], ([], 1))

    def test_hit_shaders_take_the_ray_generation_layout(self):
        self.tree.write('src/dxvk/rtx_render/rtx_test_hit.cpp', """
            class HitShader : public ManagedShader {
              SHADER_SOURCE(HitShader, VK_SHADER_STAGE_CLOSEST_HIT_BIT_KHR, test_closestHit)
              BEGIN_PARAMETER()
                SAMPLER2D(PASS_INPUT)
              END_PARAMETER()
            };""")
        self.tree.shader('test_pass', FIXED)
        # A binding of the ray generation pass's layout is not the hit shader's to list...
        self.tree.shader('test_closestHit', [(0, 'COMBINED_IMAGE_SAMPLER', 'Albedo'), (4, 'STORAGE_BUFFER', 'surfaces')])
        self.assertEqual(rsb.check(self.tree.root)[0], [])
        # ...but a type it lists differently is still a mismatch.
        self.tree.shader('test_closestHit', [(0, 'SAMPLED_IMAGE', 'Albedo')])
        problems = rsb.check(self.tree.root)[0]
        self.assertEqual(len(problems), 1)
        self.assertIn('test_closestHit (HitShader', problems[0])

    def test_variants_by_macro_and_by_generated_table(self):
        self.tree.write('src/dxvk/rtx_render/rtx_test_variants.cpp', """
            class VariantShader : public ManagedShader {
              BEGIN_PARAMETER()
                TEXTURE2D(PASS_INPUT)
              END_PARAMETER()
            };
            Rc<DxvkShader> direct() { return GET_SHADER_VARIANT(VK_SHADER_STAGE_COMPUTE_BIT, VariantShader, test_direct); }
            Rc<DxvkShader> byKey(uint32_t key) {
              switch (key) {
            #define TEST_CASE(a, b, code) \\
                    case a: \\
                      return GET_SHADER_VARIANT(VK_SHADER_STAGE_COMPUTE_BIT, VariantShader, code);
                    TEST_CASE(7, 0, test_by_macro)
                    TEST_VARIANT_TABLE(TEST_CASE)
            #undef TEST_CASE
              }
            }""")
        self.tree.write('_CompRelease_x64/src/dxvk/rtx_shaders/test_variants.h',
                        '#define TEST_VARIANT_TABLE(X) \\\n  X(0, 0, test_table_a) \\\n  X(1, 0, test_table_b)\n')
        for code in ('test_direct', 'test_by_macro', 'test_table_a', 'test_table_b'):
            self.tree.shader(code, [(0, 'SAMPLED_IMAGE', 'In')])
        self.tree.shader('test_pass', FIXED)
        self.tree.shader('test_table_b', [(0, 'COMBINED_IMAGE_SAMPLER', 'In')])
        problems, checked, missing = rsb.check(self.tree.root)
        self.assertEqual(checked, 5)
        self.assertEqual(missing, [])
        self.assertEqual(len(problems), 1)
        self.assertIn('test_table_b (VariantShader', problems[0])

    def test_nothing_to_check_is_an_error(self):
        # A tree that was not built: no compiled shader.
        code, output = self.run_main()
        self.assertEqual(code, 2)
        self.assertIn('no compiled shader matched a declaration', output)
        # Not a runtime tree at all.
        self.tree.root = self.tree.root / 'nowhere'
        code, output = self.run_main()
        self.assertEqual(code, 2)
        self.assertIn('rtx_shader_manager.h', output)


if __name__ == '__main__':
    unittest.main()
