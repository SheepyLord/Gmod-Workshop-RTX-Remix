"""check_pack.py's Remix mod check reads each layer as USD does: a layer USD cannot parse, or a material out of
/RootNode/Looks, is an error. The failure it was made for: a content pack's packer (2026-12-08) cut each material
block at the previous `over`, the Shader of the material before, so its layers' braces did not balance and USD
refused them, while check_pack reported 0 errors."""
import contextlib
import io
import re
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
SCRIPTS = REPO / 'skills' / 'workshop-content-pack' / 'scripts'
sys.path.insert(0, str(SCRIPTS))
import check_pack  # noqa: E402
import usd_refs  # noqa: E402

MAT = re.compile(r'over "mat_([0-9A-F]{16})"')
HASHES = ('00000000000A0001', '00000000000A0002', '00000000000A0003')
TOOLKIT = check_pack.find_toolkit()

# Texts USD's parser refuses, each with the words text_outline says about it.
REFUSED = {
    'over "A"\n{\n}\n}\n': "a '}' that closes nothing",
    'over "A"\n{\n    over "B"\n    {\n': 'the body of /A never closed',
    'over "A"\n{\n    over "B"\n    {\n    }\n    over "B"\n    {\n    }\n}\n': 'prim /A/B given twice',
    'over "A"\n': 'prim "A" has no { } body',
    'over "A"\n{\n    asset a = @./x.dds\n}\n': 'an asset path not closed on its line',
    'over "A"\n{\n    string s = "open\n}\n': 'a string not closed on its line',
    'over "A" (\n    doc = """never\n)\n{\n}\n': 'a """ string never closed',
    'over "A" (\n    doc = "x"\n{\n}\n': "a '(' never closed",
    'over "A"\n{\n    over "B"\n    {\n    }\n    }\n    over "C"\n    {\n    }\n}\n': "a '}' that closes nothing",
}
# Texts USD reads: braces in metadata, strings, comments, asset paths and time samples open no prim.
VALID = ('over "RootNode" (\n    customData = {\n        dictionary d = {\n            int a = 1\n        }\n    }\n'
         '    doc = """{ not a brace"""\n)\n{\n    # a comment { with a brace\n    string s = "}{"\n'
         "    string q = '{'\n    asset a = @./odd{name}.dds@\n    asset e = @@\n    rel r = </RootNode/Looks>\n"
         '    float f.timeSamples = {\n        0: 1,\n    }\n    over "Looks"\n    {\n'
         '        def Material "mat_0123456789ABCDEF"\n        {\n            def Shader "Shader"\n            {\n'
         '            }\n        }\n    }\n}\n')
# The same prim name in two variants is no repeat.
VARIANTS = ('over "A" (\n    variantSets = "v"\n)\n{\n    variantSet "v" = {\n'
            '        "one" {\n            over "B"\n            {\n            }\n        }\n'
            '        "two" {\n            over "B"\n            {\n            }\n        }\n    }\n}\n')


def source_layer(key, hashes):
    """A layer as rpai writes it: /RootNode/Looks/mat_<hash>/Shader, each with a texture of its own."""
    lines = ['#usda 1.0', '(', '    doc = "Remix PBR AI layer for %s"' % key, '    upAxis = "Z"', ')', '',
             'over "RootNode"', '{', '    over "Looks"', '    {']
    for digest in hashes:
        lines += ['        over "mat_%s"' % digest, '        {', '            over "Shader"', '            {',
                  '                uniform asset info:mdl:sourceAsset = @AperturePBR_Opacity.mdl@',
                  '                asset inputs:diffuse_texture = @../textures/%s/%s.a.rtex.dds@ (' % (key, digest),
                  '                    colorSpace = "auto"', '                )', '            }', '        }', '']
    lines += ['    }', '}', '']
    return '\n'.join(lines)


def blocks(text, cut_at_previous_over):
    """Each material block of a source layer, from its own header (right) or from the previous `over` (the bug)."""
    out = []
    for match in MAT.finditer(text):
        start = text.rfind('over ', 0, match.start()) if cut_at_previous_over else match.start()
        depth, i = 0, text.index('{', match.end())
        while True:
            depth += {'{': 1, '}': -1}.get(text[i], 0)
            if depth == 0:
                break
            i += 1
        out.append(text[start:i + 1])
    return out


def packed_layer(source, cut_at_previous_over=False):
    """The packer's output: the blocks put back under /RootNode/Looks."""
    body = '\n'.join('        ' + block for block in blocks(source, cut_at_previous_over))
    return '#usda 1.0\n(\n    doc = "packed"\n)\n\nover "RootNode"\n{\n    over "Looks"\n    {\n%s\n    }\n}\n' % body


class Outline(unittest.TestCase):
    def outline(self, text):
        return usd_refs.text_outline('#usda 1.0\n' + text)

    def test_prims_nest_and_other_braces_open_none(self):
        prims, problems = self.outline(VALID)
        self.assertEqual(problems, [])
        self.assertEqual(prims, [('/RootNode', 2), ('/RootNode/Looks', 20),
                                 ('/RootNode/Looks/mat_0123456789ABCDEF', 22),
                                 ('/RootNode/Looks/mat_0123456789ABCDEF/Shader', 24)])

    def test_variants_are_not_repeats(self):
        prims, problems = self.outline(VARIANTS)
        self.assertEqual(problems, [])
        self.assertEqual([path for path, _ in prims], ['/A', '/A/B', '/A/B'])

    def test_what_usd_refuses(self):
        for text, words in REFUSED.items():
            with self.subTest(text=text):
                _prims, problems = self.outline(text)
                self.assertTrue(any(words in problem for _, problem in problems), problems)

    def test_line_of_a_stray_brace_is_where_usd_stops(self):
        # The stray brace on line 7 closes /A early; USD, too, stops at the last one, on line 11.
        _prims, problems = self.outline(list(REFUSED)[-1])
        self.assertEqual(problems, [(11, "a '}' that closes nothing (USD: syntax error at '}')")])


class Layout(unittest.TestCase):
    def test_materials_where_remix_reads_them(self):
        prims = [('/RootNode', 1), ('/RootNode/Looks', 2), ('/RootNode/Looks/mat_3D50DE8B3E6E698', 3),
                 ('/RootNode/Looks/mat_3D50DE8B3E6E698/Shader', 4), ('/RootNode/Looks/mat_0000000000000001', 5),
                 ('/RootNode/Looks/mat_0000000000000001/shader_1f', 6), ('/RootNode/Looks/Glass', 7)]
        hashes, errors = check_pack.material_layout(prims)
        # The runtime reads the name's hex with strtoull: 15 digits are the zero-padded hash.
        self.assertEqual(hashes, ['03D50DE8B3E6E698', '0000000000000001'])
        self.assertEqual(errors, [])

    def test_cut_blocks_out_of_place(self):
        prims = [('/RootNode', 1), ('/RootNode/Looks', 2), ('/RootNode/Looks/Looks', 3),
                 ('/RootNode/Looks/Looks/mat_0000000000000001', 4), ('/RootNode/Looks/Shader', 5),
                 ('/RootNode/mat_0000000000000002', 6), ('/RootNode/Shader', 7)]
        hashes, errors = check_pack.material_layout(prims)
        self.assertEqual(hashes, [])
        self.assertEqual([line for line, _ in errors], [3, 4, 5, 6, 7])
        self.assertIn('sits at /RootNode/Looks/Looks/mat_0000000000000001', errors[1][1])
        self.assertIn('a Shader outside any material', errors[2][1])


class CheckMod(unittest.TestCase):
    def setUp(self):
        scratch = REPO / 'out' / 'tmp'  # AGENTS.md rule 9: test scratch inside the repository
        scratch.mkdir(parents=True, exist_ok=True)
        self.temp = tempfile.TemporaryDirectory(dir=scratch, prefix='check_pack_usda_')
        self.root = Path(self.temp.name)

    def tearDown(self):
        self.temp.cleanup()

    def mod(self, layers):
        """A mod: mod.usda with one sub-layer per (key, text), and every texture its source layer names."""
        mod = self.root / 'pbr_test'
        (mod / 'models').mkdir(parents=True)
        subs = ',\n'.join('        @./models/%s.usda@' % key for key in layers)
        (mod / 'mod.usda').write_text('#usda 1.0\n(\n    subLayers = [\n%s\n    ]\n)\n' % subs, encoding='utf-8')
        for key, text in layers.items():
            (mod / 'models' / (key + '.usda')).write_text(text, encoding='utf-8')
            for digest in MAT.findall(text):
                texture = mod / 'textures' / key / (digest + '.a.rtex.dds')
                texture.parent.mkdir(parents=True, exist_ok=True)
                texture.write_bytes(b'DDS ' + bytes(124))
        return mod

    def check(self, mod, toolkit=None):
        report = check_pack.Report()
        stdout = io.StringIO()
        with contextlib.redirect_stdout(stdout):
            check_pack.check_mod(report, str(mod), [], toolkit)
        return report, stdout.getvalue()

    def test_a_packed_layer_passes(self):
        mod = self.mod({'robin': packed_layer(source_layer('robin', HASHES))})
        report, text = self.check(mod)
        self.assertEqual(report.errors, 0, text)
        self.assertIn('ok    layer models/robin: 3 materials, 3 textures, 0 MB, every reference present, '
                      'prims nested in place', text)

    def test_blocks_cut_at_the_previous_over_do_not_parse(self):
        # The real failure: three blocks, the first from `over "Looks"` and the others from the Shader before them.
        mod = self.mod({'robin': packed_layer(source_layer('robin', HASHES), cut_at_previous_over=True)})
        report, text = self.check(mod)
        self.assertEqual(report.errors, 1, text)
        self.assertRegex(text, r"ERROR layer models/robin\.usda does not parse as USD, line \d+: a '\}' that closes "
                               r"nothing \(USD: syntax error at '\}'\); Remix skips the layer and all 3 materials")
        self.assertNotIn('ok    layer models/robin', text)

    def test_cut_blocks_that_balance_put_materials_out_of_place(self):
        # With two blocks the extra { and } cancel out: USD reads the layer, and Remix misses the first material.
        mod = self.mod({'robin': packed_layer(source_layer('robin', HASHES[:2]), cut_at_previous_over=True)})
        report, text = self.check(mod)
        self.assertEqual(report.errors, 1, text)
        self.assertIn('a prim Looks inside /RootNode/Looks (a material block cut at the wrong place?)', text)
        self.assertIn('material mat_00000000000A0001 sits at /RootNode/Looks/Looks/mat_00000000000A0001', text)
        self.assertNotIn('ok    layer models/robin', text)

    def test_only_the_broken_layer_fails(self):
        mod = self.mod({'robin': packed_layer(source_layer('robin', HASHES)),
                        'march': packed_layer(source_layer('march', HASHES), cut_at_previous_over=True)})
        report, text = self.check(mod)
        self.assertEqual(report.errors, 1, text)
        self.assertIn('ok    layer models/robin: 3 materials', text)
        self.assertIn('ERROR layer models/march.usda does not parse as USD', text)

    @unittest.skipUnless(TOOLKIT, 'no RTX Remix Toolkit on this machine')
    def test_usd_itself_agrees(self):
        mod = self.mod({'robin': packed_layer(source_layer('robin', HASHES)),
                        'march': packed_layer(source_layer('march', HASHES), cut_at_previous_over=True),
                        'cyrene': packed_layer(source_layer('cyrene', HASHES[:2]), cut_at_previous_over=True)})
        layers = {key: str(mod / 'models' / (key + '.usda')) for key in ('robin', 'march', 'cyrene')}
        opened = check_pack.usd_open(TOOLKIT, list(layers.values()))
        self.assertIsInstance(opened, dict, opened)
        self.assertEqual(opened[layers['robin']], '')
        self.assertRegex(opened[layers['march']], r"^syntax error at '\}' in </> on line \d+$")
        self.assertEqual(opened[layers['cyrene']], '')  # USD reads it; only the layout check sees the misplacement
        report, text = self.check(mod, TOOLKIT)
        self.assertEqual(report.errors, 2, text)
        self.assertIn("USD (the RTX Remix Toolkit's) opened 3 of 4 layers", text)
        self.assertIn("USD itself: syntax error at '}'", text)
        self.assertIn('ok    layer models/robin: 3 materials, 3 textures, 0 MB, every reference present, '
                      'USD opened it', text)
        self.assertNotIn(' in file ', text)

    @unittest.skipUnless(TOOLKIT, 'no RTX Remix Toolkit on this machine')
    def test_usd_refuses_what_the_outline_refuses(self):
        paths = {}
        for index, text in enumerate(list(REFUSED) + [VALID, VARIANTS]):
            path = self.root / ('case%d.usda' % index)
            path.write_text('#usda 1.0\n' + text, encoding='utf-8')
            paths[str(path)] = text
        opened = check_pack.usd_open(TOOLKIT, list(paths))
        self.assertIsInstance(opened, dict, opened)
        for path, text in paths.items():
            with self.subTest(text=text):
                self.assertEqual(bool(opened[path]), text in REFUSED, opened[path])
        self.assertIn('on line 11', opened[list(paths)[len(REFUSED) - 1]])


if __name__ == '__main__':
    unittest.main()
