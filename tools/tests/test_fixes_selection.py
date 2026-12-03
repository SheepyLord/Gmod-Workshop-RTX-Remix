"""Run the fixes add-on's branch selection and optional module gates in LuaJIT."""
from pathlib import Path
import subprocess
import unittest

from test_leftovers_lua import LUAJIT, REPO


class SelectionTests(unittest.TestCase):
    def test_native_selection_uses_no_lua_branch_identifier(self):
        fixes = REPO / "packages/fixes"
        for relative in ("garrysmod/garrysmod/addons/remixbinary/lua/autorun/cl_rtx.lua",
                         "garrysmod/garrysmod/addons/rtx_water/lua/rtx_water/cl_native.lua",
                         "source/debug/addon/lua/autorun/client/rtx_debug.lua"):
            with self.subTest(relative=relative):
                lines = (fixes / relative).read_text(encoding="utf-8").splitlines()
                code = "\n".join(line.partition("--")[0] for line in lines)
                self.assertNotRegex(code, r"\bBRANCH\b")

    def test_the_64_bit_game_is_told_by_its_architecture(self):
        # ADR 0329: BRANCH says "unknown" in the public branch's 64-bit game, so a test of BRANCH for the 64-bit
        # features turned the Lights pages, ToPBR and the API flashlight off there. Only the one-time reset of the
        # light updaters may name the branch.
        root = REPO / "packages/fixes/garrysmod/garrysmod/addons/remixbinary/lua"
        for path in sorted(root.rglob("*.lua")):
            with self.subTest(path=path.relative_to(root).as_posix()):
                text = path.read_text(encoding="utf-8")
                self.assertNotIn('BRANCH == "x86-64" or BRANCH == "chromium"', text)
                if path.name != "cl_rtx_settings.lua":
                    self.assertNotIn('BRANCH == "x86-64"', text)

    @unittest.skipUnless(LUAJIT, "LuaJIT is not installed")
    def test_get_texture_retries_a_transient_nil(self):
        # ADR 0332: cl_rtx.lua's block, run alone against a stand-in IMaterial whose GetTexture misses a given number
        # of calls: a texture after one or two misses comes back, a material without one answers nil after three
        # calls, a hit costs one call, and loading the block twice wraps once.
        source = (REPO / "packages/fixes/garrysmod/garrysmod/addons/remixbinary/lua/autorun/cl_rtx.lua").read_text(
            encoding="utf-8")
        start = source.index("-- NATIVELOADER-GETTEXTURE-RETRY")
        block = source[start:source.index("-- END-NATIVELOADER-GETTEXTURE-RETRY", start)]
        harness = """
local meta = { }
local calls, misses = 0, 0
meta.GetTexture = function(material, name)
    calls = calls + 1
    if misses > 0 then misses = misses - 1 return nil end
    return material.textures[name]
end
function FindMetaTable(name) assert(name == "IMaterial") return meta end
function isfunction(value) return type(value) == "function" end
local chunk = assert(loadstring(BLOCK))
chunk() chunk()
local skin = { textures = { ["$basetexture"] = "gwen" } }
local function ask(miss, material, name)
    calls, misses = 0, miss
    return meta.GetTexture(material, name), calls
end
local value, n = ask(0, skin, "$basetexture") assert(value == "gwen" and n == 1, "a hit costs one call")
value, n = ask(1, skin, "$basetexture") assert(value == "gwen" and n == 2, "one miss is asked again")
value, n = ask(2, skin, "$basetexture") assert(value == "gwen" and n == 3, "two misses are asked again")
value, n = ask(3, skin, "$basetexture") assert(value == nil and n == 3, "at most three calls")
value, n = ask(0, skin, "$bumpmap") assert(value == nil and n == 3, "a texture the material lacks is nil")
assert(meta.NativeLoaderGetTexture ~= meta.GetTexture, "the original is kept")
io.write("PASS get texture retry", "\\n")
""".replace("BLOCK", "[==[" + block + "]==]")
        script = REPO / "out/tmp/get_texture_retry_harness.lua"
        script.parent.mkdir(parents=True, exist_ok=True)
        script.write_text(harness, encoding="utf-8")
        try:
            result = subprocess.run([LUAJIT, str(script)], capture_output=True, text=True, timeout=20)
        finally:
            script.unlink(missing_ok=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("PASS get texture retry", result.stdout)

    @unittest.skipUnless(LUAJIT, "LuaJIT is not installed")
    def test_client_autoruns(self):
        harness = Path(__file__).with_name("fixes_selection_harness.lua")
        result = subprocess.run([LUAJIT, str(harness), str(REPO)], capture_output=True, text=True, timeout=20)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("PASS fixes selection", result.stdout)


if __name__ == "__main__":
    unittest.main()
