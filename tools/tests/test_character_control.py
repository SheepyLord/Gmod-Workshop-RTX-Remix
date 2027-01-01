"""Check NPC takeovers, the generated stance, and what hooks can do from inside Life's verdicts."""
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
    def test_a_hook_that_removes_one_of_the_pair_ends_the_takeover(self):
        self.assertIn("PASS removal during takeover", self.fixture().stdout)

    def test_clearance_and_authored_pairs(self):
        result = self.fixture()
        self.assertIn("PASS generated stance", result.stdout)

    def fixture(self):
        result = subprocess.run(
            [LUAJIT, str(TESTS / "character_control.lua"), "fixture", str(LUA),
             str(TESTS / "hotloader_active_harness.lua")],
            cwd=ROOT,
            text=True,
            capture_output=True,
            timeout=30,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        return result


@unittest.skipUnless(LUAJIT, "LuaJIT is unavailable")
class VerdictTests(unittest.TestCase):
    """The second half of character_control.lua, inside the Life harness with its landing and state fixtures."""

    def play(self, name):
        cases = (TESTS / "character_control.lua").read_text(encoding="utf-8").split("\ndo return end\n")
        self.assertEqual(len(cases), 2)
        harness = (TESTS / "hotloader_life_harness.lua").read_text(encoding="utf-8")
        dispatch = "STUB=arg[3]"
        self.assertEqual(harness.count(dispatch), 1)
        fixtures = [(TESTS / f).read_text(encoding="utf-8") for f in ("character_impact.lua", "character_state_life.lua")]
        program = harness.replace(dispatch, "\n".join(fixtures + [cases[1], dispatch]))
        result = subprocess.run(
            [LUAJIT, "-", name, LUA.as_posix(), (TESTS / "hotloader_life_stub.lua").as_posix()],
            input=program, text=True, encoding="utf-8", errors="replace", capture_output=True, timeout=60,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("PASS " + name, result.stdout)

    def test_stage_and_blow_hooks_find_the_injury_paid_and_cannot_evade_a_death(self):
        self.play("verdict_hooks")

    def test_a_drop_ends_its_own_grip_when_no_flight_begins(self):
        self.play("verdict_grip")

    def test_a_shot_of_the_same_tick_is_settled_before_a_grip_opens_or_closes(self):
        self.play("verdict_pickup")

    def test_repeated_refusals_and_a_raised_silent_landing(self):
        self.play("verdict_reports")

    def test_a_head_hit_decides_nothing_where_nobody_can_faint(self):
        self.play("verdict_chance")


if __name__ == "__main__":
    unittest.main()
