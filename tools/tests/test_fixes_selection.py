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

    @unittest.skipUnless(LUAJIT, "LuaJIT is not installed")
    def test_client_autoruns(self):
        harness = Path(__file__).with_name("fixes_selection_harness.lua")
        result = subprocess.run([LUAJIT, str(harness), str(REPO)], capture_output=True, text=True, timeout=20)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("PASS fixes selection", result.stdout)


if __name__ == "__main__":
    unittest.main()
