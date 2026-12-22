"""What a Remix mod's USD files and a script's option values may reach (runtime patch 0150, ADR 0455)."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
import runtime_patch_text as patches  # noqa: E402
from test_runtime_mod_option_layers import POLICY, POLICY_TEST, SCRIPT, VS  # noqa: E402

REPO = patches.REPO
RESOLVER = 'src/dxvk/rtx_render/rtx_fork_mod_resolver.cpp'
PLUGIN = 'src/usd-plugins/RemixModResolver/plugInfo.json'
SHIPPED = REPO / 'packages/runtime/files/usd/plugins/RemixModResolver/resources/plugInfo.json'
MOD = 'src/dxvk/rtx_render/rtx_mod_usd.cpp'
OPTION = 'src/dxvk/rtx_render/rtx_option.cpp'
CONFIG = 'src/util/config/config.cpp'


class ModPathTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.patch = patches.read(patches.one_patch(150))

    def order(self, text, *parts):
        at = -1
        for part in parts:
            found = text.find(part, at + 1)
            self.assertNotEqual(found, -1, f'missing, or out of order: {part}')
            at = found

    @unittest.skipUnless(os.name == 'nt' and VS.is_dir(), 'MSVC x64 Build Tools unavailable')
    def test_the_path_rule_compiled_from_the_whole_series(self):
        """The rule's own cases: every spelling of another computer and of a device refused, a mod's own files kept."""
        policy, cases = patches.rebuilt(POLICY), patches.rebuilt(POLICY_TEST)
        self.assertIn('testResolvablePaths();', cases)
        scratch = REPO / 'out' / 'tmp'
        scratch.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix='mod-paths-', dir=scratch) as directory:
            root = Path(directory)
            for path, text in ((POLICY, policy), (POLICY_TEST, cases)):
                (root / path).parent.mkdir(parents=True, exist_ok=True)
                (root / path).write_text(text, encoding='utf-8')
            script = root / 'run.ps1'
            script.write_text(SCRIPT, encoding='utf-8')
            result = subprocess.run(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', str(script),
                                     '-Repo', str(REPO), '-Scratch', str(root)], capture_output=True, text=True, timeout=300)
            self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
            self.assertRegex(result.stdout, r'PASS mod layer policy: \d+ checks')

    def test_usd_asks_the_runtimes_resolver(self):
        """USD takes only a type that a shipped plugin names, chosen before anything asks USD for a resolver."""
        source = patches.rebuilt(RESOLVER)
        self.assertIn('class RemixModResolver : public pxr::ArDefaultResolver', source)
        self.assertIn('modPathResolvable(assetPath) ? pxr::ArDefaultResolver::_Resolve(assetPath)', source)
        self.assertIn('modPathResolvable(resolvedPath.GetPathString()) ? pxr::ArDefaultResolver::_OpenAsset', source)
        self.order(source, 'pxr::Ar_DefineResolver<RemixModResolver, pxr::ArDefaultResolver>();',
                   'pxr::ArSetPreferredResolver("dxvk::RemixModResolver");')
        self.order(patches.file_block(self.patch, MOD), 'registerModResolver();', 'RegisterPlugins(pluginsDir);', 'checkModResolver();')

    def test_the_package_ships_the_plugin_that_names_it(self):
        text = patches.rebuilt(PLUGIN)
        self.assertEqual(json.loads(text), json.loads(SHIPPED.read_text(encoding='utf-8')))
        types = json.loads(text)['Plugins'][0]['Info']['Types']
        self.assertEqual(types, {'dxvk::RemixModResolver': {'bases': ['ArDefaultResolver'], 'implementsContexts': True}})

    def test_the_lookups_beside_usd_ask_the_same_rule(self):
        added = patches.added_lines(self.patch, MOD)
        self.assertIn('if (!modPathResolvable(resolvedTexturePath)) {', added)
        self.assertIn('[](const std::string& path) { return !modPathResolvable(path); }), sublayers.end());', added)

    def test_a_text_option_is_one_line(self):
        added = patches.added_lines(self.patch, OPTION)
        self.assertIn('case OptionType::String: return isOneLine(text) && Config::parseOptionValue(text, *value.string);', added)
        self.assertIn('return u < 0x20 || u == 0x7f;', added)
        # And no value becomes two lines of a settings file, whoever set it.
        self.order(patches.file_block(self.patch, CONFIG), r'if (line.second.find_first_of("\r\n") != std::string::npos) {',
                   'continue;', 'stream << line.first << " = " << line.second')

    def test_the_counts_scripts_may_set_have_an_end(self):
        for path, name, largest in (('src/dxvk/rtx_render/rtx_postFx.h', 'motionBlurSampleCount', '64u'),
                                    ('src/dxvk/rtx_render/rtx_precipitation.h', 'maxParticles', '500000'),
                                    ('src/dxvk/rtx_render/rtx_atmosphere.h', 'cloudViewSamples', '256u'),
                                    ('src/dxvk/rtx_render/rtx_atmosphere.h', 'cloudViewSamplesMax', '256u')):
            text = patches.file_block(self.patch, path)
            self.assertIn(f'{name},', text)
            self.assertIn(f'args.maxValue = {largest}', patches.added_lines(self.patch, path), name)

    def test_no_later_patch_drops_them(self):
        live = patches.live_added_lines()
        for path, line in ((MOD, 'registerModResolver();'), (MOD, 'checkModResolver();'),
                           (MOD, 'if (!modPathResolvable(resolvedTexturePath)) {')):
            self.assertTrue(any(line == kept.strip() for kept in live[path]), f'{path}: {line}')


if __name__ == '__main__':
    unittest.main()
