"""Check the active body, platform, grip and handoff together on generated carriers."""

import os
from pathlib import Path
import shutil
import subprocess
import unittest


REPO = Path(__file__).resolve().parents[2]
LUA = REPO / "packages/model-hotloader/mmd_hotloader/lua/mmdhl"
FIXTURE = Path(__file__).with_name("hotloader_active_harness.lua")
SCENES = Path(__file__).with_name("character_motion.lua")
LUAJIT = shutil.which("luajit") or shutil.which(
    str(Path(os.environ.get("LOCALAPPDATA", "")) / "Programs/LuaJIT/bin/luajit.exe")
)


@unittest.skipUnless(LUAJIT, "LuaJIT is unavailable")
class CharacterMotionTests(unittest.TestCase):
    def test_platform_grip_clearance_and_handoff(self):
        result = subprocess.run(
            [LUAJIT, str(SCENES), "fixture", str(LUA), str(FIXTURE)],
            cwd=REPO,
            capture_output=True,
            encoding="utf-8",
            errors="replace",
            timeout=45,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("PASS character motion", result.stdout)


if __name__ == "__main__":
    unittest.main()
