"""Check the active controller's generated stance with real arm/torso intersection tests."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]
LUA = ROOT / "packages/model-hotloader/mmd_hotloader/lua/mmdhl"
TESTS = Path(__file__).resolve().parent
LUAJIT = shutil.which("luajit") or shutil.which(
    str(Path(os.environ.get("LOCALAPPDATA", "")) / "Programs/LuaJIT/bin/luajit.exe")
)


@unittest.skipUnless(LUAJIT, "LuaJIT is unavailable")
class StandingRoomTests(unittest.TestCase):
    def test_clearance_and_authored_pairs(self):
        result = subprocess.run(
            [LUAJIT, str(TESTS / "character_control.lua"), "fixture", str(LUA),
             str(TESTS / "hotloader_active_harness.lua")],
            cwd=ROOT,
            text=True,
            capture_output=True,
            timeout=30,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("PASS generated stance", result.stdout)


if __name__ == "__main__":
    unittest.main()
