"""Verify the RTX fixes' NikNaks fallback (ADR 0388): the native patch niknaks-fallback (the twenty-third), its
complete files and SDK-free C++ regression, the Lua that stands in for NikNaks, and the autoruns that use it."""
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

from test_fixes_native_inputs import LICENSES, REPO, VS, run_regression

FOLDER = LICENSES / 'niknaks-fallback'
PATCH = FOLDER / 'niknaks-fallback.patch'
BEFORE = '36a904743cf8db2cce1a886c0a9a4c1060afdf2d'
TREE = 'a882f07bcd48e1e3097aba5fb27f45ca2ffeb094'
LUA = REPO / 'packages/fixes/garrysmod/garrysmod/addons/remixbinary/lua'
LUAJIT = shutil.which('luajit') or next((str(path) for path in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if path.is_file()), None)


def blob_id(path):
    if not path.exists():
        return '0' * 40
    data = path.read_bytes().replace(b'\r\n', b'\n')
    return hashlib.sha1(b'blob ' + str(len(data)).encode('ascii') + b'\0' + data).hexdigest()


def text(path):
    return path.read_bytes().decode('utf-8').replace('\r\n', '\n')


class NativePatchTests(unittest.TestCase):
    def test_patch_order_and_tree(self):
        pins = json.loads((REPO / 'tools/ci/pins.json').read_bytes())['fixes']
        patches = pins['patches']
        self.assertEqual(Path(patches[21]).stem, 'render-thread-vars')
        self.assertEqual(patches[22], PATCH.relative_to(REPO).as_posix())
        if patches[-1] == patches[22]:
            self.assertEqual(pins['patched_tree']['source'], TREE)
        readme = (FOLDER / 'README.md').read_text(encoding='utf-8')
        self.assertIn(TREE, readme)
        self.assertIn(BEFORE, readme)

    def test_complete_files_match_both_sides_of_the_patch(self):
        copies = {p.relative_to(FOLDER).as_posix() for part in ('source', 'tests')
                  for p in (FOLDER / part).rglob('*') if p.is_file()}
        patch = PATCH.read_text(encoding='utf-8')
        blocks = re.findall(r'^diff --git a/(\S+) b/\1\n(?:new file mode \d+\n)?'
                            r'index ([0-9a-f]{40})\.\.([0-9a-f]{40})', patch, re.M)
        self.assertEqual(len(blocks), patch.count('diff --git '))
        self.assertEqual({name for name, _, _ in blocks}, copies)
        scratch = REPO / 'out/tmp'
        scratch.mkdir(parents=True, exist_ok=True)
        with tempfile.TemporaryDirectory(prefix='niknaks-fallback-patch-', dir=scratch) as directory:
            root = Path(directory)
            subprocess.run(['git', 'init', '--quiet', root], check=True)
            for part in ('source', 'tests'):
                shutil.copytree(FOLDER / part, root / part)
            for name, _, after in blocks:
                self.assertEqual(blob_id(root / name), after, name)
            subprocess.run(['git', '-C', root, 'apply', '--reverse', '--whitespace=nowarn', PATCH], check=True)
            for name, before, _ in blocks:
                self.assertEqual(blob_id(root / name), before, name)

    def test_the_module_registers_the_reader_and_lua_errors_never_unwind_through_it(self):
        module = text(FOLDER / 'source/module.cpp')
        self.assertIn('#include "map_reader_lua.h"', module)
        startup = module.index('AstraStartup::RegisterLua(LUA);')
        self.assertGreater(module.index('RTXMapReader::RegisterLua(LUA);'), startup)
        binding = text(FOLDER / 'source/map_reader_lua.cpp')
        # The reader callback runs in a protected call: a Lua error must not unwind through C++ frames.
        self.assertIn('L->PCall(2, 1, 0)', binding)
        self.assertNotRegex(binding, r'->Call\(')
        # The map is read through Lua's file system, never by path, and LZMA lumps through tier1's decoder.
        reader = text(FOLDER / 'source/map_reader.cpp')
        self.assertNotRegex(reader + binding, r'fopen|ifstream|CreateFile')
        self.assertIn('CLZMA lzma;', binding)
        # Written from Valve's format: no NikNaks file is named or copied.
        for source in (reader, binding, text(FOLDER / 'source/map_reader.h')):
            self.assertNotIn('niknaks/', source.lower())

    @unittest.skipUnless(os.name == 'nt' and VS.is_dir(), 'MSVC x64 Build Tools unavailable')
    def test_standalone_regression(self):
        result = run_regression(FOLDER / 'tests/map_reader_test.cpp')
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS map reader', result.stdout)


class LuaTests(unittest.TestCase):
    @unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
    def test_the_fallback_answers_as_the_fixes_expect(self):
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('niknaks_fallback_harness.lua')), str(REPO)],
                                cwd=REPO, capture_output=True, encoding='utf-8', errors='replace', timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS niknaks fallback', result.stdout)

    def test_cl_rtx_keeps_loading_without_niknaks(self):
        source = text(LUA / 'autorun/cl_rtx.lua')
        self.assertNotRegex(source, r'(?m)^require\("niknaks"\)')
        attempt = source.index('pcall(function() require("niknaks") end)')
        fallback = source.index('include("remixlua/niknaks_fallback.lua")')
        install = source.index('RTXNikNaksFallback.Install()')
        self.assertLess(source.index('NATIVELOADER_RTX_NORMAL_LOAD'), attempt)
        self.assertLess(attempt, fallback)
        self.assertLess(fallback, install)
        self.assertLess(install, source.index('LoadSubAddons()'))
        self.assertIn('CreateClientConVar("rtx_niknaks_fallback", "0", true, false', source)
        # The native module is chosen before: the reader is in it.
        self.assertLess(source.index('loadNative("RTXFixesBinary"'), attempt)

    def test_server_and_sub_files_do_not_stop_without_niknaks(self):
        server = text(LUA / 'autorun/sv_rtx.lua')
        self.assertIn('pcall(function() require("niknaks") end)', server)
        self.assertNotRegex(server, r'(?m)^\s*require\("niknaks"\)')
        self.assertIn('AddCSLuaFile("remixlua/niknaks_fallback.lua")', server)
        for name in ('remixlua/cl/cl_rtx_light_updater.lua', 'remixlua/cl/customrender/cl_displacement_renderer.lua',
                     'remixlua/cl/customrender/cl_rtx_meshed_world_renderer.lua',
                     'remixlua/cl/customrender/cl_rtx_skybox_boundary_renderer.lua'):
            with self.subTest(name=name):
                source = text(LUA / name)
                self.assertIn('if NikNaks == nil then require("niknaks") end', source)
                self.assertNotRegex(source, r'(?m)^require\("niknaks"\)')
        # ADR 0389: the package carries no NikNaks. No part provides includes/modules/niknaks.lua, so on a server that
        # blocks client Lua the multiplayer initializer hands require("niknaks") to the game's own require.
        modules = [p for p in (REPO / 'packages').rglob('niknaks.lua') if 'includes' in p.parts]
        self.assertEqual(modules, [])
        self.assertFalse((REPO / 'packages/fixes/garrysmod/garrysmod/addons/niknaks').exists())
        # A real NikNaks loaded after the fallback compares NikNaks.VERSION with its own before it takes over.
        fallback = text(LUA / 'remixlua/niknaks_fallback.lua')
        self.assertRegex(fallback, r'(?m)^\s+VERSION = 0,$')
        self.assertRegex(fallback, r'(?m)^\s+Version = 0,$')
        self.assertTrue((LUA / 'remixlua/niknaks_fallback.lua').is_file())


if __name__ == '__main__':
    unittest.main()
