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
    def test_client_autoruns(self):
        harness = Path(__file__).with_name("fixes_selection_harness.lua")
        result = subprocess.run([LUAJIT, str(harness), str(REPO)], capture_output=True, text=True, timeout=20)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("PASS fixes selection", result.stdout)


if __name__ == "__main__":
    unittest.main()
