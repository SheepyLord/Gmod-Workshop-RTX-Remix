"""Compile the GPL fixes' F1 bind cache and R19 Lua input regressions with MSVC, and verify their patch sources."""
import hashlib
import json
import os
import re
import subprocess
import tempfile
import unittest
from pathlib import Path

REPO = Path(__file__).resolve().parents[2]
LICENSES = REPO / 'packages/fixes/licenses/oversized-skinning'
VS = Path(os.environ.get('ProgramFiles(x86)', 'C:/Program Files (x86)')) / 'Microsoft Visual Studio/2022/BuildTools'
TESTS = {
    'lua_path_policy': (LICENSES / 'autopbr/tests/lua_path_policy_test.cpp', 'PASS lua path policy:'),
    'rtxwater_lua_input': (LICENSES / 'rtxwater/source/rtx_water/test/lua_input_test.cpp', 'PASS rtxwater lua input:'),
    'bind_decision_cache': (LICENSES / 'bind-cache/tests/bind_decision_cache_test.cpp', 'PASS bind decision cache'),
    'bind_console_controls': (LICENSES / 'bind-cache/tests/bind_console_controls_test.cpp', 'PASS bind console controls'),
}
SCRIPT = '''param([string]$Repo, [string]$Source, [string]$Name, [string]$Scratch)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $Repo 'tools/lib/VsDevEnv.psm1') -Force
Enter-VsDevEnv | Out-Null
$env:TEMP = $Scratch
$env:TMP = $Scratch
Set-Location -LiteralPath $Scratch
& cl.exe /nologo /EHsc /std:c++17 /W4 /WX /UNDEBUG /utf-8 $Source "/Fe$Name.exe" "/Fo$Name.obj"
if ($LASTEXITCODE -ne 0) { exit $LASTEXITCODE }
& (Join-Path $Scratch "$Name.exe")
exit $LASTEXITCODE
'''


def run_regression(source: Path) -> subprocess.CompletedProcess:
    """Compile one standalone C++17 test with assertions and run it, retaining the caller's CL switches."""
    scratch = REPO / 'out/tmp'
    scratch.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix=f'{source.stem}-', dir=scratch) as directory:
        root = Path(directory)
        script = root / 'run.ps1'
        script.write_text(SCRIPT, encoding='utf-8')
        return subprocess.run(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', str(script),
                               '-Repo', str(REPO), '-Source', str(source), '-Name', source.stem, '-Scratch', str(root)],
                              capture_output=True, text=True, timeout=180)


class FixesNativeInputTests(unittest.TestCase):
    def compile_and_run(self, name: str) -> None:
        source, expected = TESTS[name]
        self.assertTrue(source.is_file(), source)
        result = run_regression(source)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn(expected, result.stdout)

    @unittest.skipUnless(os.name == 'nt' and VS.is_dir(), 'MSVC x64 Build Tools unavailable')
    def test_lua_path_policy(self):
        self.compile_and_run('lua_path_policy')

    @unittest.skipUnless(os.name == 'nt' and VS.is_dir(), 'MSVC x64 Build Tools unavailable')
    def test_rtxwater_lua_input(self):
        self.compile_and_run('rtxwater_lua_input')

    @unittest.skipUnless(os.name == 'nt' and VS.is_dir(), 'MSVC x64 Build Tools unavailable')
    def test_bind_decision_cache(self):
        self.compile_and_run('bind_decision_cache')

    @unittest.skipUnless(os.name == 'nt' and VS.is_dir(), 'MSVC x64 Build Tools unavailable')
    def test_bind_console_controls(self):
        self.compile_and_run('bind_console_controls')

    def test_bind_controls_use_the_client_console(self):
        source = LICENSES / 'bind-cache/source'
        tracker = (source / 'd3d9_texture_tracker.cpp').read_text(encoding='utf-8')
        module = (source / 'module.cpp').read_text(encoding='utf-8')
        self.assertIn('GetInterface<GarrysMod::Lua::ILuaConVars>(GMOD_LUACONVARS_INTERFACE)', tracker)
        self.assertIn('s_bindControls.Open(*console, factory, stats, BindControlChanged, FCVAR_NONE, FCVAR_ARCHIVE)', tracker)
        self.assertIn('s_bindControls.Changed(var->GetName())', tracker)
        self.assertIn('s_bindControls.Close(BindControlChanged)', tracker)
        self.assertIn('static ConCommand stats(BindConsole::Stats, BindStats,', tracker)
        self.assertIn('D3D9TextureTracker::RegisterBindControls(g_commandCvar)', module)
        self.assertIn('D3D9TextureTracker::UnregisterBindControls()', module)
        close = module.split('GMOD_MODULE_CLOSE() {', 1)[1]
        self.assertLess(close.index('UnregisterTextureCleanupCommands()'), close.index('UnregisterLua(LUA)'))

    def test_bind_patch_and_source(self):
        folder = LICENSES / 'bind-cache'
        patch = folder / 'bind-cache.patch'
        pins = json.loads((REPO / 'tools/ci/pins.json').read_bytes())['fixes']
        patches = pins['patches']
        self.assertTrue(patches[16].endswith('/game-rescan/game-rescan.patch'))
        self.assertEqual(patches[17], patch.relative_to(REPO).as_posix())
        self.assertTrue(patches[18].endswith('/hook-entry/hook-entry.patch'))
        # Git's full blob IDs bind even unchanged lines in a complete GPL source copy.
        files = set()
        for block in patch.read_text(encoding='utf-8').split('diff --git a/')[1:]:
            path = block.split(' ', 1)[0]
            expected = re.search(r'^index [a-f0-9]{40}\.\.([a-f0-9]{40})', block, re.M)
            self.assertIsNotNone(expected, path)
            data = (folder / path).read_bytes().replace(b'\r\n', b'\n')
            blob = b'blob ' + str(len(data)).encode('ascii') + b'\0' + data
            self.assertEqual(hashlib.sha1(blob).hexdigest(), expected[1], path)
            files.add(path)
        copies = {p.relative_to(folder).as_posix() for part in ('source', 'tests')
                  for p in (folder / part).rglob('*') if p.is_file()}
        self.assertEqual(files, copies)

    def test_the_copies_match_the_patches(self):
        # Each new file of a patch is also in the copy beside it, byte for byte once line endings agree.
        for patch, root in ((LICENSES / 'autopbr/lua-paths.patch', LICENSES / 'autopbr'),
                            (LICENSES / 'rtxwater/rtxwater-lua-input.patch', LICENSES / 'rtxwater')):
            text = patch.read_text(encoding='utf-8')
            for block in text.split('diff --git a/')[1:]:
                path = block.split(' ', 1)[0]
                if '\nnew file mode' not in block.split('@@', 1)[0]:
                    continue
                added = [line[1:] for line in block.split('@@', 2)[2].splitlines()[1:] if line.startswith('+')]
                copy = (root / path).read_text(encoding='utf-8').replace('\r\n', '\n').rstrip('\n').split('\n')
                self.assertEqual(added, copy, f'{patch.name}: {path}')


if __name__ == '__main__':
    unittest.main()
