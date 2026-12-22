"""The runtime build's check that every key of the package's Remix layers is an option the runtime declares (R2,
ADR 0447). The tree below is made up, with each form of declaration the runtime source uses."""
import contextlib
import io
import os
import shutil
import sys
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / 'tools'))
import remix_layer_options as rlo  # noqa: E402

FILES = {
    # The macros' own definitions name a category and a name that are no option.
    'src/dxvk/rtx_render/rtx_option.h': '''
#define RTX_OPTION_FULL(category, type, name, value, environment, flags, description, ...) \\
  public: inline static RtxOption<type> name = RtxOption<type>::privateMacroFactory(category, #name, type(value), description);
#define RTX_OPTION_ENV(category, type, name, value, environmentVar, description) RTX_OPTION_FULL(category, type, name, value, environment, 0, description, \\
    args.environment = environmentVar )
#define RTX_OPTION(category, type, name, value, description) RTX_OPTION_FULL(category, type, name, value, "", 0, description, {})
''',
    'src/dxvk/rtx_render/rtx_options.h': '''
  class RtxOptions {
    RTX_OPTION("rtx", bool, enableRaytracing, true, "Enables ray tracing (the scene, the UI).");
    RTX_OPTION_FLAG("rtx", fast_unordered_set, decalTextures, {}, RtxOptionFlags::NoSave,
                    "Textures on decals, (for example, bullet holes).");
    RTX_OPTION_ENV("rtx.tonemap", TonemapOperator, tonemapOperator, TonemapOperator::Psycho17, "DXVK_TONEMAP_OPERATOR",
                   "Tonemapping operator. " "Supported: 0, 1, 2.");
    RTX_OPTION_ARGS("rtx.bloom", int, steps, 5, "Steps.", args.minValue = 1, args.maxValue = 8);
  };
''',
    # A family of names made by a macro and invoked twice: moon0 and moon1, nothing else.
    'src/dxvk/rtx_render/rtx_atmosphere.h': '''
#define DECLARE_MOON_OPTIONS(N)                                         \\
    inline static struct Moon##N {                                      \\
        RTX_OPTION("rtx.atmosphere.moon" #N, bool, enabled, false,      \\
                   "Enable moon " #N " rendering.");                    \\
        RTX_OPTION("rtx.atmosphere.moon" #N, float, phase, 0.5f,        \\
                   "Moon " #N " phase [0,1].");                         \\
    } moon##N

    DECLARE_MOON_OPTIONS(0);
    DECLARE_MOON_OPTIONS(1);
#undef DECLARE_MOON_OPTIONS
''',
    # A category given by a named constant in another header.
    'src/dxvk/rtx_render/rtx_numos_policy.h': '''
namespace enhancedSky {
  inline constexpr char weatherCategory[] = "rtx.atmosphere.numos.weather";
}
''',
    'src/dxvk/rtx_render/rtx_numos_weather.h': '''
    RTX_OPTION(enhancedSky::weatherCategory, bool, followGame, true, "Follow the game's weather.");
''',
    # Options registered from the NUMOS library's table at start-up; this tree has no clone of the library.
    'src/dxvk/rtx_render/rtx_numos_settings.cpp': '// registers rtx.atmosphere.numos.<setting> from numos::settingInfos()\n',
    # Names pasted together by an X-macro: their prefix is known, the names are not.
    'src/dxvk/rtx_render/rtx_weather.h': '''
#define WEATHER_PRESET_RTX_OPTION_FOR(presetName, type, fieldName, defaultVal)                     \\
  RTX_OPTION("rtx.weather.preset." #presetName, type, presetName##_##fieldName, defaultVal,        \\
             "Weather preset '" #presetName "' value for " #fieldName ".")
''',
    # A dynamic namespace: any key under the prefix is an option.
    'src/dxvk/rtx_render/rtx_gpu_overrides.h': '''
    static constexpr const char* kGraphicsPresetPrefix = "rtx.gpuOverride.graphicsPreset.";
''',
    'src/dxvk/rtx_render/rtx_gpu_overrides.cpp': '''
    auto registerNamespace = [](const char* prefix, OptionType type) { RtxOptionManager::registerDynamicNamespace(ns); };
    registerNamespace(kGraphicsPresetPrefix, OptionType::String);
''',
    # The DXVK and D3D9 settings.
    'src/d3d9/d3d9_options.cpp': '''
    this->maxFrameLatency = config.getOption<int32_t>("d3d9.maxFrameLatency", 0);
    this->hud = config.getOption<std::string>("dxvk.hud", "");
''',
}

# The NUMOS library's table, as its clone has it: a deprecated row carries NUMOS_SETTING_NO_SAVE, a moon row stands for
# each of the header's moons.
NUMOS_TABLE = '''// NUMOS_SETTING(type, name, default, "conf key", min, max, flags, "description")
#ifndef NUMOS_SETTING
#define NUMOS_SETTING(type, name, def, key, mn, mx, flags, desc)
#endif
NUMOS_SETTING(float, cloudBase, 1300.0f, "rtx.atmosphere.cloudBase", NUMOS_NO_MIN, NUMOS_NO_MAX, 0,
  "The height of the clouds, in meters (above the ground).")
NUMOS_SETTING(Vector3, cloudColor, Vector3(1.0f, 1.0f, 1.0f), "rtx.atmosphere.cloudColor", 0.0f, 1.0f,
  NUMOS_SETTING_NO_SEED, "The clouds' colour.")
NUMOS_SETTING(float, cloudScale, 0.0f, "rtx.atmosphere.cloudScale", 0.0f, NUMOS_NO_MAX,
  NUMOS_SETTING_NO_SAVE | NUMOS_SETTING_NO_SEED, "Deprecated: replaced by rtx.atmosphere.worldScale.")
NUMOS_MOON_SETTING(float, phase, -1.0f, "phase", -1.0f, 1.0f, 0, "The moon's phase.")
NUMOS_MOON_SETTING(float, angularRadius, 0.5f, "angularRadius", 0.0f, 9.0f, NUMOS_SETTING_NO_SAVE, "Deprecated.")
#undef NUMOS_SETTING
'''
NUMOS_HEADER = '''constexpr uint32_t kMaxMoons = 2;
#define NUMOS_SETTING(type, name, def, key, mn, mx, flags, desc) type name = def;
'''


class RemixLayerOptionsTest(unittest.TestCase):
    def setUp(self):
        scratch = REPO / 'out' / 'tmp'
        self.root = Path(tempfile.mkdtemp(dir=scratch if scratch.is_dir() else None))
        self.tree = self.root / 'tree'
        for rel, text in FILES.items():
            self.write(rel, text)

    def tearDown(self):
        shutil.rmtree(self.root, ignore_errors=True)

    def write(self, rel, text):
        path = self.tree / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding='utf-8')

    def layer(self, text, name='layer.conf'):
        path = self.root / name
        path.write_text(text, encoding='utf-8')
        return path

    def run_check(self, *confs):
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = rlo.main(['--tree', str(self.tree)] + [a for c in confs for a in ('--conf', str(c))])
        return code, out.getvalue()

    def test_every_form_of_declaration_is_read(self):
        names = rlo.read_tree(self.tree).names
        for name in ('rtx.enableRaytracing', 'rtx.decalTextures', 'rtx.tonemap.tonemapOperator', 'rtx.bloom.steps',
                     'rtx.atmosphere.moon0.enabled', 'rtx.atmosphere.moon1.phase',
                     'rtx.atmosphere.numos.weather.followGame', 'd3d9.maxFrameLatency', 'dxvk.hud'):
            self.assertIn(name, names)
        # The macros' parameters are no option, and only the invoked moons exist.
        for name in ('category.name', 'rtx.atmosphere.moon2.enabled', 'rtx.atmosphere.moonN.enabled'):
            self.assertNotIn(name, names)

    def test_declared_keys_pass(self):
        layer = self.layer('# a comment\n\nrtx.enableRaytracing = True\nrtx.decalTextures = 0xAA, -0xBB\n'
                           'rtx.tonemap.tonemapOperator = 6\nrtx.bloom.steps = 5\n'
                           'rtx.atmosphere.moon1.phase = 0.2\nrtx.atmosphere.numos.weather.followGame = False\n'
                           'rtx.gpuOverride.graphicsPreset.RTX4060 = Medium\nd3d9.maxFrameLatency = 1\ndxvk.hud = 0\n')
        code, text = self.run_check(layer)
        self.assertEqual(code, 0, text)
        self.assertIn('9 keys in 1 layers: 9 declared, 0 undeclared, 0 unchecked', text)

    def test_a_key_no_runtime_option_names_fails_with_its_line(self):
        # The classic layer's keys that the runtime ignored (R2): the check names each with its line.
        layer = self.layer('rtx.enableRaytracing = True\nrtx.tonemap.finalizeWithACES = True\n'
                           'rtx.atmosphere.moon2.enabled = True\nrtx.bloom.Steps = 5\n')
        code, text = self.run_check(layer)
        self.assertEqual(code, 1)
        self.assertIn('UNDECLARED layer.conf:2 rtx.tonemap.finalizeWithACES', text)
        self.assertIn('UNDECLARED layer.conf:3 rtx.atmosphere.moon2.enabled', text)
        self.assertIn('UNDECLARED layer.conf:4 rtx.bloom.Steps', text)  # names are case-sensitive
        self.assertNotIn('rtx.enableRaytracing', text)

    def test_names_the_source_cannot_list_are_unchecked_not_failed(self):
        layer = self.layer('rtx.atmosphere.numos.cloudDensity = 1\nrtx.weather.preset.clear.clear_cloudDensity = 1\n')
        code, text = self.run_check(layer)
        self.assertEqual(code, 0, text)
        self.assertIn('UNCHECKED layer.conf:1 rtx.atmosphere.numos.cloudDensity', text)
        self.assertIn('UNCHECKED layer.conf:2 rtx.weather.preset.clear.clear_cloudDensity', text)
        self.assertIn('2 unchecked', text)

    def test_a_declaration_in_a_comment_or_a_disabled_block_is_none(self):
        # A merge can leave an option commented out instead of deleted, as NVIDIA's rtx_neecache.h of 2023-05-11 held
        # four: the runtime does not have it, and a layer that sets it must stop the build.
        self.write('src/dxvk/rtx_render/rtx_gone.h', '''
  // RTX_OPTION("rtx.gone", float, lineComment, 1.f, "Gone.");
  /* RTX_OPTION("rtx.gone", float, blockComment, 1.f, "Gone."); */
  // A line comment goes on when its line ends in a backslash: \\
  RTX_OPTION("rtx.gone", float, continuedComment, 1.f, "Gone.");
#if 0
  RTX_OPTION("rtx.gone", float, disabledBlock, 1.f, "Gone.");
#endif
  // return config.getOption<bool>("rtx.gone.setting", false);
''')
        keys = ['rtx.gone.' + name for name in (
            'lineComment', 'blockComment', 'continuedComment', 'disabledBlock', 'setting')]
        code, text = self.run_check(self.layer(''.join('%s = 1\n' % key for key in keys)))
        self.assertEqual(code, 1, text)
        for number, key in enumerate(keys, 1):
            self.assertIn('UNDECLARED layer.conf:%d %s\n' % (number, key), text)
        self.assertIn('5 keys in 1 layers: 0 declared, 5 undeclared, 0 unchecked', text)

    def test_a_disabled_block_ends_at_its_own_endif(self):
        # The first #endif after an #if 0 can belong to a condition inside it. Only a literal condition is evaluated: a
        # declaration under a build's own condition counts.
        self.write('src/dxvk/rtx_render/rtx_nested.h', '''
#if 0
  #ifdef WITH_RTXIO
  RTX_OPTION("rtx.nested", bool, inner, true, "Off.");
  #else
  RTX_OPTION("rtx.nested", bool, innerElse, true, "Off.");
  #endif
  RTX_OPTION("rtx.nested", bool, afterTheInnerEndif, true, "Off.");
#else
  RTX_OPTION("rtx.nested", bool, elseOfTheBlock, true, "On.");
#endif
#if 1
  RTX_OPTION("rtx.nested", bool, certain, true, "On.");
#else // the other branch of a certain condition
  RTX_OPTION("rtx.nested", bool, elseOfTheCertain, true, "Off.");
#endif
#if (0)
  RTX_OPTION("rtx.nested", bool, inBrackets, true, "Off.");
#elif defined(WITH_RTXIO)
  RTX_OPTION("rtx.nested", bool, elifOfTheBlock, true, "On in some builds.");
#endif
#ifdef WITH_RTXIO
  RTX_OPTION("rtx.nested", bool, conditional, true, "On in some builds.");
#endif
  const char* shader = R"(
#if 0
)";
  RTX_OPTION("rtx.nested", bool, afterAShader, true, "The #if stood in a string.");
''')
        names = [name for name in rlo.read_tree(self.tree).names if name.startswith('rtx.nested.')]
        self.assertEqual(sorted(names), ['rtx.nested.' + name for name in (
            'afterAShader', 'certain', 'conditional', 'elifOfTheBlock', 'elseOfTheBlock')])

    def test_comments_and_strings_do_not_hide_a_live_declaration(self):
        # Comments between the arguments, comment marks and quotes inside strings and characters: each option is live,
        # and is reported at its own line although an earlier copy of it is commented out.
        self.write('src/dxvk/rtx_render/rtx_live.h', '''  // RTX_OPTION("rtx.live", float, first, 0.f, "As it was.");
  /*
  RTX_OPTION("rtx.live", float, first, 0.f, "As it was before.");
  */
  RTX_OPTION("rtx.live", float, first /* nits */, 1.f, "See https://example.com/a and /* this.");
  RTX_OPTION("rtx.live", /* the "old", wide one */ float, second, 1.f, "Its end: */");
  RTX_OPTION("rtx.live", // the "new" one
             float, third, 1.f, R"(Raw "text" // with /* marks)");
  const char quote = '"', slash = '/';
  const int million = 1'000'000; RTX_OPTION("rtx.live", int, fourth, 1'000, "Digits.");
''')
        # A category's name is read from live code too, not from the comment that keeps the old one.
        self.write('src/dxvk/rtx_render/a_policy.h',
                   '// inline constexpr char weatherCategory[] = "rtx.atmosphere.weather";\n')
        code, text = self.run_check(self.layer(
            'rtx.live.first = 1\nrtx.live.second = 1\nrtx.live.third = 1\nrtx.live.fourth = 1\n'
            'rtx.atmosphere.numos.weather.followGame = False\n'))
        self.assertEqual(code, 0, text)
        self.assertIn('5 keys in 1 layers: 5 declared', text)
        self.assertNotIn('NOTE', text)
        names = rlo.read_tree(self.tree).names
        self.assertEqual([names['rtx.live.' + name].rsplit(':')[-1] for name in ('first', 'second', 'third', 'fourth')],
                         ['5', '6', '7', '10'])

    def test_the_enhanced_skys_settings_are_read_from_the_librarys_table(self):
        # With the NUMOS clone in the tree its table says which names the runtime registers: a deprecated setting is
        # not one of them, and neither is an invented or a misspelt name.
        self.write('submodules/numos/include/numos/settings_fields.inl', NUMOS_TABLE)
        self.write('submodules/numos/include/numos/settings.h', NUMOS_HEADER)
        names = rlo.read_tree(self.tree).names
        self.assertEqual(sorted(name for name in names if name.startswith('rtx.atmosphere.numos.')),
                         ['rtx.atmosphere.numos.' + name for name in (
                             'cloudBase', 'cloudColor', 'moon0.phase', 'moon1.phase', 'weather.followGame')])
        code, text = self.run_check(self.layer(
            'rtx.atmosphere.numos.cloudBase = 900\nrtx.atmosphere.numos.moon1.phase = 0.5\n'
            'rtx.atmosphere.numos.weather.followGame = False\nrtx.atmosphere.numos.cloudScale = 2\n'
            'rtx.atmosphere.numos.thisNeverExisted = 1\nrtx.atmosphere.numos.weather.folowGame = False\n'
            'rtx.atmosphere.numos.moon2.phase = 0.5\nrtx.atmosphere.numos.moon1.angularRadius = 1\n'))
        self.assertEqual(code, 1)
        self.assertIn('UNDECLARED layer.conf:4 rtx.atmosphere.numos.cloudScale (deprecated in the NUMOS table, not '
                      'registered: submodules/numos/include/numos/settings_fields.inl:9)', text)
        for line in ('5 rtx.atmosphere.numos.thisNeverExisted', '6 rtx.atmosphere.numos.weather.folowGame',
                     '7 rtx.atmosphere.numos.moon2.phase', '8 rtx.atmosphere.numos.moon1.angularRadius'):
            self.assertIn('UNDECLARED layer.conf:' + line, text)
        self.assertIn('8 keys in 1 layers: 3 declared, 5 undeclared, 0 unchecked', text)
        # A runtime that does not register the table has none of its settings, whatever clone lies beside it.
        (self.tree / rlo.NUMOS_REGISTRATION).unlink()
        found = rlo.read_tree(self.tree)
        self.assertEqual(found.classify('rtx.atmosphere.numos.cloudBase'), 'undeclared')

    def test_a_table_this_cannot_read_whole_leaves_its_names_unchecked(self):
        # A row in a new form must not stop a good build: its names stay unchecked, and a note names the row.
        self.write('submodules/numos/include/numos/settings_fields.inl',
                   NUMOS_TABLE + 'NUMOS_SETTING(float, haze, 1.0f, KEY(haze), 0.0f, 1.0f, 0, "Its key is a macro.")\n')
        self.write('submodules/numos/include/numos/settings.h', NUMOS_HEADER)
        code, text = self.run_check(self.layer('rtx.atmosphere.numos.cloudBase = 900\nrtx.atmosphere.numos.haze = 1\n'
                                               'rtx.atmosphere.numos.cloudScale = 2\n'))
        self.assertEqual(code, 1)
        self.assertIn('UNCHECKED layer.conf:2 rtx.atmosphere.numos.haze', text)
        self.assertIn('UNDECLARED layer.conf:3 rtx.atmosphere.numos.cloudScale', text)  # known to be deprecated
        self.assertIn('NOTE submodules/numos/include/numos/settings_fields.inl:14', text)
        self.assertIn('3 keys in 1 layers: 1 declared, 1 undeclared, 1 unchecked', text)

    def test_folders_linked_into_the_source_are_not_read(self):
        # The USD kits are linked in below src/usd-plugins/_external: thousands of headers that are not the runtime's.
        kit = self.root / 'kit'
        kit.mkdir()
        (kit / 'options.h').write_text('RTX_OPTION("rtx.kit", bool, linked, true, "A kit\'s.");\n', encoding='utf-8')
        link = self.tree / 'src' / 'usd-plugins' / '_external'
        link.parent.mkdir(parents=True)
        if os.name == 'nt':
            import _winapi
            _winapi.CreateJunction(str(kit), str(link))
        else:
            link.symlink_to(kit, target_is_directory=True)
        self.assertTrue((link / 'options.h').is_file())
        self.assertNotIn('rtx.kit.linked', rlo.read_tree(self.tree).names)

    def test_every_layer_of_the_folder_is_checked_by_default(self):
        folder = self.root / 'layers'
        folder.mkdir()
        (folder / 'a.conf').write_text('rtx.enableRaytracing = True\n', encoding='utf-8')
        (folder / 'b.conf').write_text('rtx.bloom.sigma = 0.3\n', encoding='utf-8')
        (folder / 'notes.txt').write_text('rtx.not.a.layer = 1\n', encoding='utf-8')
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            code = rlo.main(['--tree', str(self.tree), '--layers', str(folder)])
        self.assertEqual(code, 1)
        self.assertIn('UNDECLARED b.conf:1 rtx.bloom.sigma', out.getvalue())
        self.assertIn('2 keys in 2 layers', out.getvalue())

    def test_list_prints_names_only_and_says_the_rest_beside_them(self):
        # Two lists are compared and counted line by line (302 new options were counted once where there were 301), so
        # the prefixes whose names are not listed go to the error output with the count.
        out, notes = io.StringIO(), io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(notes):
            self.assertEqual(rlo.main(['--tree', str(self.tree), '--list']), 0)
        lines = out.getvalue().splitlines()
        self.assertEqual(sorted(lines), sorted(rlo.read_tree(self.tree).names))
        self.assertIn('rtx.atmosphere.moon0.enabled', lines)
        beside = notes.getvalue().splitlines()
        self.assertEqual(beside[0], '%d option names; not among them:' % len(lines))
        for prefix in ('rtx.gpuOverride.graphicsPreset.* (dynamic namespace', 'rtx.atmosphere.numos.* (not listed:',
                       'rtx.weather.preset.* (not listed:'):
            self.assertTrue(any(line.strip().startswith(prefix) for line in beside), prefix)

    def test_every_runtime_build_runs_the_check_before_compiling(self):
        # A layer key the runtime does not declare stops the build before its half hour of compiling, also in
        # GitHub's package workflow, which builds with the same script.
        script = (REPO / 'runtime' / 'build_runtime.ps1').read_text(encoding='utf-8')
        call = script.index("tools\\remix_layer_options.py') --tree $Worktree")
        self.assertLess(call, script.index('mesonbuild.mesonmain compile'))
        self.assertLess(call, script.index('if ($Verify) {\n'))  # and with -Verify, which returns there
        self.assertIn('if ($LASTEXITCODE) { throw "remix_layer_options.py', script[call:call + 400])

    def test_what_is_not_a_runtime_tree_or_a_layer_is_refused(self):
        layer = self.layer('rtx.enableRaytracing = True\n')
        out = io.StringIO()
        with contextlib.redirect_stdout(out):
            self.assertEqual(rlo.main(['--tree', str(self.root / 'nothing'), '--conf', str(layer)]), 2)
            self.assertEqual(rlo.main(['--tree', str(self.tree), '--conf', str(self.root / 'missing.conf')]), 2)
            empty = self.root / 'empty'
            (empty / 'src' / 'dxvk' / 'rtx_render').mkdir(parents=True)
            (empty / rlo.MARKER).write_text('// RTX_OPTION("rtx", bool, none, true, "Off.");\n', encoding='utf-8')
            self.assertEqual(rlo.main(['--tree', str(empty), '--conf', str(layer)]), 2)
        self.assertIn('not a runtime source tree', out.getvalue())


if __name__ == '__main__':
    unittest.main()
