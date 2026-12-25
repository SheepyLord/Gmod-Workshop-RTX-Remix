"""Exercise Life events through both client hand controllers on a synthetic carrier."""

import os
from pathlib import Path
import shutil
import subprocess
import unittest


REPO = Path(__file__).resolve().parents[2]
LUA = REPO / "packages/model-hotloader/mmd_hotloader/lua/mmdhl"
HARNESS = Path(__file__).with_name("hotloader_finger_reaction.lua")
LOCAL = Path(os.environ.get("LOCALAPPDATA", "")) / "Programs/LuaJIT/bin/luajit.exe"
LUAJIT = shutil.which("luajit") or (str(LOCAL) if LOCAL.is_file() else None)


@unittest.skipUnless(LUAJIT, "LuaJIT is not installed")
class FingerReactionTests(unittest.TestCase):
    def run_case(self, name):
        result = subprocess.run([LUAJIT, str(HARNESS), name, str(LUA)], cwd=REPO,
                                capture_output=True, encoding="utf-8", errors="replace", timeout=45)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("PASS " + name, result.stdout)

    def test_an_impact_wakes_one_hand_then_returns_to_rest(self):
        self.run_case("impact")

    def test_local_nerves_and_releases_do_not_repeat_in_lockstep(self):
        self.run_case("gestures")

    def test_poser_weapons_contact_and_off_switches_keep_control(self):
        self.run_case("ownership")

    def test_active_ragdolls_keep_their_weapon_and_release_their_free_hand(self):
        self.run_case("active")

    def test_revive_restores_weapon_grips_and_protects_manual_hands(self):
        self.run_case("revive")

    def test_client_only_corpses_receive_events_and_ignore_pickups(self):
        self.run_case("local_corpse")


if __name__ == "__main__":
    unittest.main()
