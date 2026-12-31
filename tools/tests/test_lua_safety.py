"""ADR 0454, the security review of 2026-12-21: no native function holds a pointer into its module's state while Lua may
run, and a Remix option takes text only in the form its reader knows. The RTX fixes' twenty-sixth native patch
(lua-safety), the debug module's second one and the Model Hotloader's change: their complete files, their regressions
compiled with MSVC and, with NL_FIXES_BUILT, the built debug modules while Lua comes back into them."""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

from test_fixes_native_inputs import LICENSES, REPO, VS
from test_lua_guards import folders, newest

PINS = json.loads((REPO / 'tools/ci/pins.json').read_bytes())
FIXES = LICENSES / 'lua-safety'
DEBUG = REPO / 'packages/fixes/licenses/rtxdebug'
HOTLOADER = REPO / 'packages/model-hotloader/source'
BEFORE = 'e3480b603c39a57c2036cfbfa421c019aeb21745'
TREE = '55a535c4572a5e96b1a915d03b3bd1ccdf29060d'
DEBUG_BEFORE = '46144d532c0f10ad29721d76fc5c4b817c7e3920'
DEBUG_TREE = 'a4b80166b077f158f30e3002d47a27479e98b9ae'
SCRATCH = REPO / 'out/tmp'
BUILT = os.environ.get('NL_FIXES_BUILT')
SCRIPT = '''param([string]$Repo, [string]$Fixes, [string]$Debug, [string]$Scratch)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $Repo 'tools/lib/VsDevEnv.psm1') -Force
Enter-VsDevEnv | Out-Null
$env:TEMP = $Scratch
$env:TMP = $Scratch
Set-Location -LiteralPath $Scratch
$failed = 0
$lua = @('/DGMOD_USE_SOURCESDK', "/I$(Join-Path $Repo 'third_party/gmod/include')", "/I$(Join-Path $Fixes 'tests/sdk')")
foreach ($test in @(
    @($Fixes, 'cache_walks_test', @()), @($Fixes, 'map_reader_lua_test', $lua),
    @($Debug, 'ledger_test', @()), @($Debug, 'render_policy_test', @()))) {
    $tree, $name, $options = $test
    & cl.exe /nologo /EHsc /std:c++17 /W4 /WX /UNDEBUG /utf-8 @options (Join-Path $tree "tests/$name.cpp") "/Fe$name.exe" "/Fo$name.obj"
    if ($LASTEXITCODE -ne 0) { "FAIL compile $name"; $failed++; continue }
    & (Join-Path $Scratch "$name.exe")
    if ($LASTEXITCODE -ne 0) { "FAIL run $name"; $failed++ }
}
exit $failed
'''


def blob_id(data):
    return hashlib.sha1(b'blob %d\0' % len(data) + data).hexdigest()


def text(path):
    return path.read_bytes().decode('utf-8').replace('\r\n', '\n')


def function(source, name):
    """A LUA_FUNCTION_STATIC(name) with its body."""
    at = source.index(f'LUA_FUNCTION_STATIC({name}) {{')
    return source[at:source.index('\n}\n', at)]


class PatchFiles(unittest.TestCase):
    def check(self, folder, patch):
        """The folder's complete files are the patch's after side, and the patch taken off them its before side."""
        blocks = re.findall(r'^diff --git a/(\S+) b/\1\n(?:new file mode \d+\n)?index ([0-9a-f]{40})\.\.([0-9a-f]{40})',
                            patch.read_text(encoding='utf-8'), re.M)
        self.assertEqual(len(blocks), patch.read_text(encoding='utf-8').count('diff --git '))
        self.assertNotIn(b'\r', patch.read_bytes())
        copies = {p.relative_to(folder).as_posix() for part in ('source', 'tests')
                  for p in (folder / part).rglob('*') if p.is_file()}
        self.assertEqual({name for name, _, _ in blocks}, copies)
        SCRATCH.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix='lua-safety-patch-', dir=SCRATCH) as directory:
            root = Path(directory)
            subprocess.run(['git', 'init', '--quiet', root], check=True)
            for part in ('source', 'tests'):
                shutil.copytree(folder / part, root / part)
            for name, _, after in blocks:
                self.assertEqual(blob_id((root / name).read_bytes()), after, name)
            subprocess.run(['git', '-C', root, '-c', 'core.autocrlf=false', 'apply', '--reverse', '--whitespace=nowarn', patch],
                           check=True)
            for name, before, _ in blocks:
                left = root / name
                self.assertEqual(blob_id(left.read_bytes()) if left.exists() else '0' * 40, before, name)

    def test_the_fixes_patch(self):
        patches = PINS['fixes']['patches']
        self.assertEqual(Path(patches[24]).stem, 'rigid-hardware')
        self.assertEqual(patches[25], (FIXES / 'lua-safety.patch').relative_to(REPO).as_posix())
        if patches[-1] == patches[25]:
            self.assertEqual(PINS['fixes']['patched_tree']['source'], TREE)
        readme = text(FIXES / 'README.md')
        self.assertIn(TREE, readme)
        self.assertIn(BEFORE, readme)
        self.check(FIXES, FIXES / 'lua-safety.patch')

    def test_the_debug_modules_patch(self):
        patches = PINS['rtxdebug']['patches']
        folder = DEBUG / 'lua-safety'
        self.assertIn('/engine-lines/', patches[0])
        self.assertEqual(patches[1], (folder / 'rtxdebug-lua-safety.patch').relative_to(REPO).as_posix())
        if patches[-1] == patches[1]:
            self.assertEqual(PINS['rtxdebug']['patched_tree']['source'], DEBUG_TREE)
        readme = text(folder / 'README.md')
        self.assertIn(DEBUG_TREE, readme)
        self.assertIn(DEBUG_BEFORE, readme)
        self.check(folder, folder / 'rtxdebug-lua-safety.patch')

    # What was applied after lua-safety.patch, newest first (source/Source.md): each comes off before it.
    LATER = ('character-expression', 'renderer-change-20261228', 'source-impact-indices', 'source-impact-masks',
             'source-shaders-20261227', 'alive-recovery-20261227',
             'alive6-20261225', 'alive-20261225', 'alive-20261224', 'performance-20261223',
             'layer-beneath-holes', 'loading-thread', 'first-appearance', 'bullet-damage')

    def test_the_hotloaders_patch_is_its_source(self):
        """The patches taken off the source they give, newest first, leave files without what this one adds."""
        patches = [HOTLOADER / f'{name}.patch' for name in (*self.LATER, 'lua-safety')]
        names = {name for patch in patches
                 for name in re.findall(r'^diff --git a/(mmdhl/\S+) b/\1$', patch.read_text(encoding='utf-8'), re.M)}
        self.assertIn('mmdhl/native/module.cpp', names)
        with tempfile.TemporaryDirectory(prefix='lua-safety-hotloader-', dir=SCRATCH) as directory:
            root = Path(directory)
            subprocess.run(['git', 'init', '--quiet', root], check=True)
            for name in names:
                if (HOTLOADER / name).is_file():
                    (root / name).parent.mkdir(parents=True, exist_ok=True)
                    shutil.copyfile(HOTLOADER / name, root / name)
            for patch in patches:
                subprocess.run(['git', '-C', root, '-c', 'core.autocrlf=false', 'apply', '--reverse', '--whitespace=nowarn',
                                patch], check=True)
            self.assertIn('LUA->GetTable(table)', text(root / 'mmdhl/native/module.cpp'))
            self.assertNotIn('DrawScope', text(root / 'mmdhl/native/physics.cpp'))
            self.assertFalse((root / 'mmdhl/tests/draw_scope_tests.cpp').exists())


class NothingHeldWhileLuaRuns(unittest.TestCase):
    """What the regressions cannot see: that every function of a kind takes the safe way."""

    def test_every_answer_about_the_map_holds_its_share(self):
        binding = text(newest('source/map_reader_lua.cpp'))
        self.assertIn('std::shared_ptr<const rtxmap::Map> g_map;', binding)
        self.assertNotIn('g_map.get()', binding)
        # An answer that pushes anything but numbers is built in a protected call; the others copy what they need first.
        names = re.findall(r'^LUA_FUNCTION_STATIC\((\w+)\) \{', binding, re.M)
        self.assertEqual(len(names), 29)
        direct = {'Load', 'Unload', 'IsLoaded', 'LeafAt', 'ContentsAt', 'Clusters', 'BoxOutside', 'WorldFaceBounds', 'ModelBoxes'}
        for name in names:
            body = function(binding, name)
            self.assertEqual('return answer(LUA, [' in body, name not in direct, name)
            if name in direct:
                self.assertNotIn('CreateTable', body, name)
        self.assertEqual({name for name in names if 'g_map.reset()' in function(binding, name)}, {'Load', 'Unload'})

    def test_every_text_from_lua_goes_through_the_option_policy(self):
        binding = text(newest('source/remixapi/config_lua_bindings.cpp'))
        found = 0
        for chunk in binding.split('LUA_FUNCTION(')[1:]:
            name = chunk.split(')', 1)[0]
            if 'configManager.SetConfigVariable(' in chunk and 'LUA->GetString(1)' in chunk:
                found += 1
                asked = min((chunk.find(call) for call in ('LuaMaySet(key, value', 'TextAllowed("') if call in chunk), default=-1)
                self.assertTrue(0 <= asked < chunk.index('configManager.SetConfigVariable('), name)
        self.assertEqual(found, 4)

    def test_the_texture_cache_is_not_taken_from_under_a_walk(self):
        tracker = text(newest('source/d3d9_texture_tracker.cpp'))
        self.assertEqual(len(re.findall(r'^\s+const Walk walk\((?:\*this|tracker)\);', tracker, re.M)), 3)
        for name, ask in (('void D3D9TextureTracker::ClearCache() {', 'if (m_walks.ClearWaits()) return;'),
                          ('size_t D3D9TextureTracker::InvalidateMaterialCache(const char* materialName) {',
                           'if (m_walks.MaterialWaits(materialName)) return 0;')):
            body = tracker[tracker.index(name):]
            self.assertLess(body.index(ask), body.index('InvalidateBindDecisions();'), name)

    def test_the_hotloader_reads_poses_without_metamethods(self):
        module = text(HOTLOADER / 'mmdhl/native/module.cpp')
        self.assertNotRegex(module, r'->GetTable\(|->GetField\(')
        # Nothing is pushed while a lock is held.
        for name in ('PollPackageExport', 'HandsMissingMeshes'):
            body = module[module.index(f'FUNCTION({name})'):]
            body = body[:body.index('END_FUNCTION')]
            lock = body.index('std::lock_guard')
            self.assertNotIn('push(LUA', body[lock:body.index('}', body.index(';', lock))], name)
        draw = module[module.index('FUNCTION(DrawInstance)'):]
        draw = draw[:draw.index('END_FUNCTION')]
        self.assertLess(draw.index('materialIsTranslucent('), draw.index('world().get('))
        self.assertLess(draw.index('DrawScope drawing;'), draw.index('world().get('))
        self.assertIn('DrawScope drawing;', text(HOTLOADER / 'mmdhl/native/renderer.cpp'))


@unittest.skipUnless(os.name == 'nt' and VS.is_dir(), 'MSVC x64 Build Tools unavailable')
class Regressions(unittest.TestCase):
    """The patches' SDK-free regressions, compiled with /W4 /WX on the sources as the patches leave them."""

    @classmethod
    def setUpClass(cls):
        SCRATCH.mkdir(parents=True, exist_ok=True)
        cls.directory = tempfile.TemporaryDirectory(prefix='lua-safety-', dir=SCRATCH)
        root = Path(cls.directory.name)
        fixes, debug = root / 'fixes', root / 'debug'
        for tree, parts in ((fixes, folders()), (debug, [DEBUG / 'checkout'] + [(REPO / p).parent for p in PINS['rtxdebug']['patches']])):
            for folder in parts:
                for part in ('source', 'tests'):
                    if (folder / part).is_dir():
                        shutil.copytree(folder / part, tree / part, dirs_exist_ok=True)
        script = root / 'run.ps1'
        script.write_text(SCRIPT, encoding='utf-8')
        cls.result = subprocess.run(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', str(script), '-Repo',
                                     str(REPO), '-Fixes', str(fixes), '-Debug', str(debug), '-Scratch', str(root)],
                                    capture_output=True, text=True, timeout=900)

    @classmethod
    def tearDownClass(cls):
        cls.directory.cleanup()

    def test_the_regressions_pass(self):
        output = self.result.stdout + self.result.stderr
        self.assertEqual(self.result.returncode, 0, output)
        for line in ('PASS cache walks:', 'PASS map reader in Lua:', 'Ledger tests passed', 'Rendering policy tests passed'):
            self.assertIn(line, self.result.stdout)

    @unittest.skipUnless(BUILT, 'set NL_FIXES_BUILT to a module builder output')
    def test_the_debug_modules_while_lua_comes_back_in(self):
        with tempfile.TemporaryDirectory(prefix='lua-safety-debug-', dir=SCRATCH) as directory:
            root = Path(directory)
            fixture = root / 'open_fixture'
            shutil.copytree(LICENSES / 'engine-lines/tests/open_fixture', fixture)
            shutil.copytree(FIXES / 'tests/open_fixture', fixture, dirs_exist_ok=True)
            build = subprocess.run(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File',
                                    str(Path(__file__).with_name('build_fixes_open_fixture.ps1')), str(fixture), str(root),
                                    '-OptionalModules'], capture_output=True, text=True, timeout=300)
            self.assertEqual(build.returncode, 0, build.stdout + build.stderr)
            for suffix, version, count in (('', 'VEngineCvar007', 151), ('Main', 'VEngineCvar004', 147)):
                game = root / version
                bins, gamebins, luas = (game / path for path in ('bin/win64', 'garrysmod/bin/win64', 'garrysmod/lua/bin'))
                for folder in (bins, gamebins, luas):
                    folder.mkdir(parents=True)
                shutil.copyfile(root / 'host.exe', game / 'host.exe')
                for provider in ('tier0', 'vstdlib', 'materialsystem', 'engine', 'd3d9', 'lua_shared'):
                    folder = gamebins if provider == 'lua_shared' and suffix else bins
                    shutil.copyfile(root / 'materialsystem.dll', folder / (provider + '.dll'))
                shutil.copyfile(root / 'materialsystem.dll', luas / f'gmcl_RTXFixesBinary{suffix}_win64.dll')
                name = f'gmcl_rtxdebug{suffix}_win64.dll'
                shutil.copyfile(Path(BUILT) / 'fixes/modules' / name, luas / name)
                for case in ('restore', 'owner', 'reenter'):
                    with self.subTest(module=name, case=case):
                        run = subprocess.run([str(game / 'host.exe'), name, version, str(count), case, 'debug'], cwd=game,
                                             capture_output=True, text=True, timeout=60)
                        self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
                        self.assertIn('PASS linked behavior', run.stdout)


if __name__ == '__main__':
    unittest.main()
