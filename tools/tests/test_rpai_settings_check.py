"""Offline tests of rpai's check of settings files (config.check_settings): a name nothing in rpai reads stops the run
with the file, the class, the key and the nearest known one, every preset in the repository passes, and the lists of
known names are the ones the code reads."""
import ast
import contextlib
import io
import json
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

REPO = Path(__file__).resolve().parents[2]
TOOL = REPO / 'skills' / 'mmd-remix-pbr' / 'tool'
sys.path.insert(0, str(TOOL))
from rpai import classify, cli, config  # noqa: E402


class SettingsFiles(unittest.TestCase):
    def setUp(self):
        scratch = REPO / 'out' / 'tmp'
        scratch.mkdir(parents=True, exist_ok=True)
        temp = tempfile.TemporaryDirectory(dir=scratch, prefix='rpai-settings-')
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)

    def file(self, data, name='preset.json'):
        path = self.root / name
        path.write_text(json.dumps(data, ensure_ascii=False), encoding='utf-8')
        return path

    def problems(self, data):
        """The lines of the refusal under the file's name; none when the file loads."""
        path = self.file(data)
        try:
            config.Settings.load([path])
        except config.SettingsError as error:
            first, *rest = str(error).split('\n')
            self.assertEqual(first, str(path))
            return [line.strip() for line in rest]
        return []


class CheckTests(SettingsFiles):
    def test_every_preset_in_the_repository_loads(self):
        presets = sorted((TOOL / 'presets').rglob('*.json'))
        self.assertGreater(len(presets), 20)
        for path in presets:
            with self.subTest(preset=path.name):
                config.Settings.load([path])

    def test_an_unknown_key_in_a_class_is_named_with_the_nearest_known_one(self):
        self.assertEqual(self.problems({'presets': {'cloth': {'rough': 0.6, 'rough_lvl': 0.4}}}),
                         ['class "cloth": unknown key "rough_lvl"; the nearest known one is "rough_level"'])
        self.assertEqual(self.problems({'textures': {'衣.png': {'presets': {'skin': {'roughness': 0.5}}}}}),
                         ['texture "衣.png": class "skin": unknown key "roughness"; the nearest known one is "rough"'])

    def test_every_slip_of_a_file_is_reported_at_once(self):
        self.assertEqual(self.problems({'max_sise': 2048, 'presets': {'clothes': {}, 'metal': {'f': 0.7}, 'gem': 3}}),
                         ['unknown setting "max_sise"; the nearest known one is "max_size"',
                          'unknown class "clothes"; the nearest known one is "cloth"',
                          'class "metal": unknown key "f"; the nearest known one is "f0"',
                          'class "gem": an object is expected'])

    def test_material_pins(self):
        self.assertEqual(self.problems({'presets': {'_materials': {'11': 'metl', 'x': 'cloth'}}}),
                         ['_materials: unknown class "metl"; the nearest known one is "metal"',
                          '_materials: "x" is not a material index'])
        # the pins are the whole model's: rpai never read them for one sheet
        self.assertEqual(len(self.problems({'textures': {'a.png': {'presets': {'_materials': {'11': 'metal'}}}}})), 1)

    def test_a_texture_setting_and_a_region_rule(self):
        self.assertEqual(self.problems({'textures': {'a.png': {'rough_maps': 'r.png'}}}),
                         ['texture "a.png": unknown setting "rough_maps"; the nearest known one is "rough_map"'])
        rule = {'texture': 'a.png', 'within': ['cloth'], 'class': 'metal', 'val': [0.5, 1.0]}
        self.assertEqual(self.problems({'regions': [rule]}), [])
        # a mistyped range would leave the rule without one: every texel of its classes
        self.assertEqual(self.problems({'regions': [rule, {**rule, 'stat': [0.3, 1.0]}]}),
                         ['region rule 2 (a.png): unknown key "stat"; the nearest known one is "sat"'])
        self.assertEqual(self.problems({'regions': [{**rule, 'within': ['clot'], 'class': 'metals'}]}),
                         ['region rule 1 (a.png): unknown class "metals"; the nearest known one is "metal"',
                          'region rule 1 (a.png): within: unknown class "clot"; the nearest known one is "cloth"'])
        self.assertEqual(self.problems({'regions': [{'within': ['cloth']}]}),
                         ['region rule 1 (no texture): it has no "texture"', 'region rule 1 (no texture): it has no "class"'])

    def test_doc_and_underscored_keys_are_notes(self):
        self.assertEqual(self.problems({
            'doc': 'why', '_by': 'me', 'presets': {'cloth': {'rough': 0.6, 'doc': 'silk', '_was': 0.5}},
            'textures': {'a.png': {'doc': 'body', '_source': 'x'}},
            'regions': [{'texture': 'a.png', 'class': 'metal', 'doc': 'trim', '_mark': True}]}), [])

    def test_a_slip_in_an_included_file_names_that_file(self):
        style = self.file({'presets': {'hair': {'ruogh': 0.3}}}, 'style.json')
        with self.assertRaises(config.SettingsError) as caught:
            config.Settings.load([self.file({'include': ['style.json']})])
        self.assertTrue(str(caught.exception).startswith(str(style.resolve())))

    def test_the_command_line_prints_the_refusal_without_a_traceback(self):
        path = self.file({'presets': {'cloth': {'rough_lvl': 0.4}}})

        def context(args):
            config.Settings.load(args.settings)

        with patch.object(cli, 'Context', side_effect=context), contextlib.redirect_stdout(io.StringIO()), \
                self.assertRaises(SystemExit) as stopped:
            cli.main(['generate', 'model.pmx', '--settings', str(path)])
        self.assertIn('error: ' + str(path), stopped.exception.code)  # a text is printed and exits with 1
        self.assertIn('"rough_level"', stopped.exception.code)


class KnownNamesTests(unittest.TestCase):
    """The lists are kept by hand beside the code that reads the names: both must hold the same."""

    @staticmethod
    def names_read():
        """What cli, compose and uvmask read by a literal name: (class keys, texture settings, region keys, every
        text constant)."""
        classes, textures, regions, texts = set(), set(), set(), set()
        for name in ('cli.py', 'compose.py', 'config.py', 'uvmask.py'):
            for node in ast.walk(ast.parse((TOOL / 'rpai' / name).read_text(encoding='utf-8'))):
                if name != 'config.py' and isinstance(node, ast.Constant) and isinstance(node.value, str):
                    texts.add(node.value)
                key = None
                if isinstance(node, ast.Call) and node.args and isinstance(node.args[0], ast.Constant):
                    key, call = node.args[0].value, node.func
                    if isinstance(call, ast.Name) and call.id in ('_lut', 'param'):
                        classes.add(key)
                    owner = call.value if isinstance(call, ast.Attribute) and call.attr == 'get' else None
                    if isinstance(owner, ast.Call) and getattr(owner.func, 'id', '') == 'class_params':
                        classes.add(key)
                elif isinstance(node, ast.Subscript) and isinstance(node.slice, ast.Constant):
                    key, owner = node.slice.value, node.value
                elif isinstance(node, ast.Compare) and isinstance(node.ops[0], ast.In) and isinstance(node.left, ast.Constant):
                    key, owner = node.left.value, node.comparators[0]
                if isinstance(key, str) and isinstance(owner, ast.Name):
                    {'override': textures, 'rule': regions, 'r': regions}.get(owner.id, set()).add(key)
        return classes, textures, regions, texts

    def test_the_lists_hold_what_the_code_reads(self):
        classes, textures, regions, texts = self.names_read()
        self.assertGreater(len(classes), 15)
        self.assertGreater(len(textures), 5)
        self.assertGreater(len(regions), 8)
        self.assertEqual(classes - set(classify.CLASS_KEYS), set(), 'a class key read but not known')
        self.assertEqual(textures - set(config.TEXTURE_KEYS), set(), 'a texture setting read but not known')
        self.assertEqual(regions - set(config.REGION_KEYS), set(), 'a region key read but not known')
        known = {*classify.CLASS_KEYS, *config.TEXTURE_KEYS, *config.REGION_KEYS} - {'max_size', 'presets'}  # config's own
        self.assertEqual(known - texts, set(), 'known, but nothing reads it')

    def test_the_built_in_classes_use_known_keys(self):
        for name, params in classify.CLASSES.items():
            self.assertEqual(set(params) - set(classify.CLASS_KEYS), set(), name)


if __name__ == '__main__':
    unittest.main()
