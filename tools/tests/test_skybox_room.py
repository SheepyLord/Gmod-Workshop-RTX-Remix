"""ADR 0457: the room of a map's 3D skybox stays out of the whole-map drawing. The RTX fixes' twenty-seventh native patch
(skybox-room): its complete files, its regressions compiled with MSVC (which area is the room, over maps made in memory;
the engine's code of three builds; a reader in Lua that raises errors), and the fixes' Lua that asks for it before the
map's first frame."""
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

FOLDER = LICENSES / 'skybox-room'
PATCH = FOLDER / 'skybox-room.patch'
BEFORE = '55a535c4572a5e96b1a915d03b3bd1ccdf29060d'
TREE = '743f46b018f19a6b5f8b4507b789ce5f7f4ee7c2'
LUA = REPO / 'packages/fixes/garrysmod/garrysmod/addons/remixbinary/lua'
SCRATCH = REPO / 'out/tmp'
LUAJIT = shutil.which('luajit') or next((str(path) for path in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if path.is_file()), None)
# What the finder says about the game's own maps (with NL_GAME_ROOT naming an install).
MAPS = {'gm_construct.bsp': 'camera at -1428 1645 10991 (area 1): its room stays out of the whole-map drawing '
                            '(rtx_patch_hide_skybox_room); 1049 of 5002 leafs',
        'gm_flatgrass.bsp': 'camera at 32 0 -15040 (area 2): its room stays out of the whole-map drawing '
                            '(rtx_patch_hide_skybox_room); 299 of 3610 leafs'}
SCRIPT = '''param([string]$Repo, [string]$Tree, [string]$Scratch)
$ErrorActionPreference = 'Stop'
Import-Module (Join-Path $Repo 'tools/lib/VsDevEnv.psm1') -Force
Enter-VsDevEnv | Out-Null
$env:TEMP = $Scratch
$env:TMP = $Scratch
Set-Location -LiteralPath $Scratch
$failed = 0
$lua = @('/DGMOD_USE_SOURCESDK', "/I$(Join-Path $Repo 'third_party/gmod/include')", "/I$(Join-Path $Tree 'tests/sdk')")
foreach ($test in @(@('skybox_room_test', @()), @('skybox_room_lua_test', $lua))) {
    $name, $options = $test
    & cl.exe /nologo /EHsc /std:c++17 /W4 /WX /UNDEBUG /utf-8 @options (Join-Path $Tree "tests/$name.cpp") "/Fe$name.exe" "/Fo$name.obj"
    if ($LASTEXITCODE -ne 0) { "FAIL compile $name"; $failed++; continue }
    & (Join-Path $Scratch "$name.exe")
    if ($LASTEXITCODE -ne 0) { "FAIL run $name"; $failed++ }
}
exit $failed
'''
# The block of cl_rtx.lua, run with a file that is read and closed, a module that answers, raises or is not there.
HARNESS = r'''
local said, calls, opened, closed = {}, {}, 0, 0
print = function(text) said[#said + 1] = text end
game = { GetMap = function() return "gm_test" end }
local bytes, exists = "0123456789", true
file = { Open = function(path, mode, where)
    assert(path == "maps/gm_test.bsp" and mode == "rb" and where == "GAME")
    if not exists then return nil end
    opened = opened + 1
    local at = 0
    return { Size = function() return #bytes end, Seek = function(_, offset) at = offset end,
        Read = function(_, length) return bytes:sub(at + 1, at + length) end, Close = function() closed = closed + 1 end }
end }
local block = assert(loadstring(BLOCK))
local function run(find) said = {} RTX_FindSkyboxRoom = find block() return said end
-- An older binary module has no such function: nothing is said or read.
assert(#run(nil) == 0 and opened == 0)
local got = run(function(size, reader) return true, size .. " " .. reader(3, 4) .. " " .. reader(0, 1) end)
assert(#got == 1 and got[1] == "[gmRTX-cl] 10 3456 0", got[1])
got = run(function() error("broken") end)
assert(#got == 1 and got[1]:find("broken", 1, true))
exists = false
got = run(function() error("not called") end)
assert(#got == 1 and got[1] == "[gmRTX-cl] cannot open maps/gm_test.bsp", got[1])
assert(opened == 2 and closed == 2)
io.write("PASS cl_rtx")
'''


def blob_id(data):
    return hashlib.sha1(b'blob %d\0' % len(data) + data).hexdigest()


def text(path):
    return path.read_bytes().decode('utf-8').replace('\r\n', '\n')


class PatchFiles(unittest.TestCase):
    def test_the_patch_and_its_complete_files(self):
        pins = json.loads((REPO / 'tools/ci/pins.json').read_bytes())['fixes']
        patches = pins['patches']
        self.assertEqual(Path(patches[25]).stem, 'lua-safety')
        self.assertEqual(patches[26], PATCH.relative_to(REPO).as_posix())
        if patches[-1] == patches[26]:
            self.assertEqual(pins['patched_tree']['source'], TREE)
        readme = text(FOLDER / 'README.md')
        self.assertIn(TREE, readme)
        self.assertIn(BEFORE, readme)
        patch = PATCH.read_text(encoding='utf-8')
        self.assertNotIn(b'\r', PATCH.read_bytes())
        blocks = re.findall(r'^diff --git a/(\S+) b/\1\n(?:new file mode \d+\n)?index ([0-9a-f]{40})\.\.([0-9a-f]{40})', patch, re.M)
        self.assertEqual(len(blocks), patch.count('diff --git '))
        copies = {p.relative_to(FOLDER).as_posix() for part in ('source', 'tests')
                  for p in (FOLDER / part).rglob('*') if p.is_file()}
        self.assertEqual({name for name, _, _ in blocks}, copies)
        SCRATCH.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix='skybox-room-patch-', dir=SCRATCH) as directory:
            root = Path(directory)
            subprocess.run(['git', 'init', '--quiet', root], check=True)
            for part in ('source', 'tests'):
                shutil.copytree(FOLDER / part, root / part)
            for name, _, after in blocks:
                self.assertEqual(blob_id((root / name).read_bytes()), after, name)
            subprocess.run(['git', '-C', root, '-c', 'core.autocrlf=false', 'apply', '--reverse', '--whitespace=nowarn', PATCH],
                           check=True)
            for name, before, _ in blocks:
                left = root / name
                self.assertEqual(blob_id(left.read_bytes()) if left.exists() else '0' * 40, before, name)

    def test_the_module_finds_the_code_before_it_is_patched_and_lets_go_at_the_end(self):
        source = text(newest('source/culling_patches.cpp'))
        start = source[source.index('void InitCullingPatches() {'):]
        # R_CullNode's signature begins with the bytes rtx_patch_cullnode replaces.
        self.assertLess(start.index('ResolveSkyboxRoom();'), start.index('ApplyInitialPatches();'))
        end = source[source.index('void ShutdownCullingPatches() {'):]
        self.assertLess(end.index('SyncSkyboxRoom(true);'), end.index('g_renderAreaBits = nullptr;'))
        self.assertIn('CreatePatchConVar("rtx_patch_hide_skybox_room", "1"', source)
        sync = source[source.index('void SyncCullingPatches() {'):]
        self.assertIn('SyncSkyboxRoom();', sync[:sync.index('\n}\n')])
        # The names the signature audit reads (tools/qa/hook_signature_audit.py), so that a game update shows there.
        for name in ('CullNodeAreas', 'DrawLeaf'):
            self.assertIn(f'constexpr auto {name} = EngineLine::Select(SkyboxRoom::{name}X, SkyboxRoom::{name}Classic);', source)
            self.assertIn(f'ScanFunctionEntry(engine, {name}, ', source)


class FixesLua(unittest.TestCase):
    def setUp(self):
        self.source = text(LUA / 'autorun/cl_rtx.lua')

    def test_the_room_is_looked_for_before_the_first_frame(self):
        at = self.source.index('if RTX_FindSkyboxRoom then')
        # In the autorun itself, not in a hook or a timer: Remix keeps what it has once seen while that is out of view.
        self.assertTrue(self.source[:at].endswith('\n'))
        self.assertLess(self.source.index('loadNative("RTXFixesBinary"'), at)
        self.assertLess(at, self.source.index('local function LoadSubAddons()'))

    @unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
    def test_the_file_is_read_and_closed_whatever_the_module_does(self):
        at = self.source.index('if RTX_FindSkyboxRoom then')
        block = self.source[at:self.source.index('\nend\n', at) + 5]
        SCRATCH.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix='skybox-room-lua-', dir=SCRATCH) as directory:
            script = Path(directory) / 'run.lua'
            script.write_text(f'local BLOCK = [==[{block}]==]\n{HARNESS}', encoding='utf-8')
            result = subprocess.run([LUAJIT, str(script)], capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(result.stdout, 'PASS cl_rtx')

    def test_the_switch_is_on_the_settings_page(self):
        page = text(LUA / 'remixlua/cl/cl_rtx_settings.lua')
        self.assertIn('AddPatchCheckBox(NL("Hide the 3D Skybox\'s Room"), "rtx_patch_hide_skybox_room")', page)


@unittest.skipUnless(os.name == 'nt' and VS.is_dir(), 'MSVC x64 Build Tools unavailable')
class Regressions(unittest.TestCase):
    """The patch's SDK-free regressions, compiled with /W4 /WX on the sources as the patches leave them."""

    @classmethod
    def setUpClass(cls):
        SCRATCH.mkdir(parents=True, exist_ok=True)
        cls.directory = tempfile.TemporaryDirectory(prefix='skybox-room-', dir=SCRATCH)
        cls.root = Path(cls.directory.name)
        tree = cls.root / 'fixes'
        for folder in folders():
            for part in ('source', 'tests'):
                if (folder / part).is_dir():
                    shutil.copytree(folder / part, tree / part, dirs_exist_ok=True)
        script = cls.root / 'run.ps1'
        script.write_text(SCRIPT, encoding='utf-8')
        cls.result = subprocess.run(['powershell', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', str(script), '-Repo',
                                     str(REPO), '-Tree', str(tree), '-Scratch', str(cls.root)],
                                    capture_output=True, text=True, timeout=900)

    @classmethod
    def tearDownClass(cls):
        cls.directory.cleanup()

    def test_the_regressions_pass(self):
        output = self.result.stdout + self.result.stderr
        self.assertEqual(self.result.returncode, 0, output)
        self.assertIn('PASS skybox room\n', self.result.stdout.replace('\r\n', '\n'))
        self.assertIn('PASS skybox room in Lua: 60 answers', self.result.stdout)

    def test_the_games_own_maps(self):
        root = os.environ.get('NL_GAME_ROOT')
        maps = Path(root) / 'garrysmod/maps' if root else None
        if not maps or not all((maps / name).is_file() for name in MAPS):
            self.skipTest('set NL_GAME_ROOT to an install of the game')
        for name, expected in MAPS.items():
            run = subprocess.run([str(self.root / 'skybox_room_test.exe'), str(maps / name)], capture_output=True, text=True, timeout=60)
            self.assertEqual(run.returncode, 0, run.stdout + run.stderr)
            self.assertEqual(run.stdout.strip(), '3D skybox ' + expected)


if __name__ == '__main__':
    unittest.main()
