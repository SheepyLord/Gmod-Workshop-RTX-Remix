"""Verify the RTX fixes' map interface (ADR 0390): remixlua/rtx_map.lua answers alike from NikNaks and from the
fixes' own reader, the autoruns start it, and nothing in the package stands in for NikNaks or carries it (ADR 0389)."""
import os
from pathlib import Path
import re
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
ADDONS = REPO / 'packages/fixes/garrysmod/garrysmod/addons'
LUA = ADDONS / 'remixbinary/lua'
LUAJIT = shutil.which('luajit') or next((str(path) for path in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if path.is_file()), None)

# The only Lua files of the fixes part that name the global NikNaks, and why: the interface calls NikNaks' public
# methods, cl_rtx.lua tries to load it when it is not loaded, the debug agent reports whether it is.
NAMES_NIKNAKS = {
    'remixbinary/lua/remixlua/rtx_map.lua',
    'remixbinary/lua/autorun/cl_rtx.lua',
    'rtx_agent/lua/autorun/client/rtx_agent.lua',
}


def text(path):
    return path.read_bytes().decode('utf-8').replace('\r\n', '\n')


def code(source):
    """Lua without its comments."""
    source = re.sub(r'--\[(=*)\[.*?\]\1\]', '', source, flags=re.S)
    return re.sub(r'--[^\n]*', '', source)


class MapInterfaceTests(unittest.TestCase):
    @unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
    def test_the_interface_answers_alike_from_both_sources(self):
        result = subprocess.run([LUAJIT, str(Path(__file__).with_name('rtx_map_harness.lua')), str(REPO)],
                                cwd=REPO, capture_output=True, encoding='utf-8', errors='replace', timeout=30)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS rtx map', result.stdout)

    def test_the_interface_calls_niknaks_and_never_sets_it(self):
        source = code(text(LUA / 'remixlua/rtx_map.lua'))
        self.assertNotRegex(source, r'(?<![\w.])NikNaks\s*=(?!=)')
        self.assertNotRegex(source, r'NikNaks\.\w+\s*=(?!=)')
        self.assertNotIn('VERSION', source, 'never asks NikNaks for its version (the user, 2026-12-11)')
        self.assertIn('local NIKNAKS_METHODS = {', source)

    def test_cl_rtx_starts_the_interface(self):
        source = text(LUA / 'autorun/cl_rtx.lua')
        self.assertNotRegex(source, r'(?m)^require\("niknaks"\)')
        self.assertNotIn('niknaks_fallback', source)
        self.assertNotIn('rtx_niknaks_fallback', source)
        attempt = source.index('pcall(function() require("niknaks") end)')
        include = source.index('include("remixlua/rtx_map.lua")')
        start = source.index('RTXMap.Start()')
        self.assertLess(source.index('NATIVELOADER_RTX_NORMAL_LOAD'), attempt)
        self.assertLess(attempt, include)
        self.assertLess(include, start)
        self.assertLess(start, source.index('LoadSubAddons()'))
        # The native module is chosen before: the reader is in it.
        self.assertLess(source.index('loadNative("RTXFixesBinary"'), attempt)

    def test_the_server_sends_the_interface(self):
        server = text(LUA / 'autorun/sv_rtx.lua')
        self.assertIn('pcall(function() require("niknaks") end)', server)
        self.assertNotRegex(server, r'(?m)^\s*require\("niknaks"\)')
        self.assertIn('AddCSLuaFile("remixlua/rtx_map.lua")', server)
        self.assertNotIn('niknaks_fallback', server)

    def test_nothing_in_the_package_stands_in_for_niknaks(self):
        named = set()
        for path in ADDONS.rglob('*.lua'):
            rel = path.relative_to(ADDONS).as_posix()
            self.assertNotIn('niknaks', path.name.lower(), rel)
            source = code(text(path))
            if re.search(r'(?<![\w.])NikNaks(?!\w)', source):
                named.add(rel)
            self.assertNotIn('RTXFallback', source, rel)
            self.assertNotIn('RTXNikNaksFallback', source, rel)
            self.assertNotRegex(source, r'NikNaks\.CurrentMap\s*:', rel)
        self.assertEqual(named, NAMES_NIKNAKS)

    def test_the_package_carries_no_niknaks(self):
        # ADR 0389: no part provides includes/modules/niknaks.lua, so on a server that blocks client Lua the
        # multiplayer initializer hands require("niknaks") to the game's own require.
        modules = [p for p in (REPO / 'packages').rglob('niknaks.lua') if 'includes' in p.parts]
        self.assertEqual(modules, [])
        self.assertFalse((ADDONS / 'niknaks').exists())
        self.assertFalse((LUA / 'remixlua/niknaks_fallback.lua').exists())


if __name__ == '__main__':
    unittest.main()
