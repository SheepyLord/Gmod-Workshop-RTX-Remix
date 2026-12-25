"""Check the verified multiplayer client's optional map reader startup with the packaged autorun."""

import json
import os
from pathlib import Path
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
FIXES = REPO / "packages/fixes"
ROOT = "garrysmod/garrysmod/addons/remixbinary/lua/"
CLIENT = FIXES / ROOT / "autorun/cl_rtx.lua"
SERVER = FIXES / ROOT / "autorun/sv_rtx.lua"
HARNESS = Path(__file__).with_name("verified_map_reader_harness.lua")
LOCAL = Path(os.environ.get("LOCALAPPDATA", "")) / "Programs/LuaJIT/bin/luajit.exe"
LUAJIT = shutil.which("luajit") or (str(LOCAL) if LOCAL.is_file() else None)


class VerifiedMapReaderTests(unittest.TestCase):
    @unittest.skipUnless(LUAJIT, "LuaJIT is not installed")
    def test_optional_map_module_and_guest_delivery(self):
        # An explicit server list prevents another add-on in the same virtual folder from joining the download.
        files = json.loads((FIXES / "files.json").read_text(encoding="utf-8"))["files"]
        expected = {"remixlua/rtx_map.lua"}
        for path in files:
            if not path.startswith(ROOT) or not path.endswith(".lua"):
                continue
            name = path[len(ROOT):]
            if name.startswith(("remixlua/cl/", "remixlua/sh/", "patcher/")) and "/tests/" not in name:
                expected.add(name)
        command = [LUAJIT, str(HARNESS), str(CLIENT), str(SERVER), "|".join(sorted(expected))]
        result = subprocess.run(command, cwd=REPO, capture_output=True,
                                encoding="utf-8", errors="replace", timeout=20)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("PASS verified map reader", result.stdout)


if __name__ == "__main__":
    unittest.main()
