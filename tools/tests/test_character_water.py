"""Focused checks for passive displacement, finite swimming and water recovery."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
FOLDER = REPO / "packages/model-hotloader/mmd_hotloader/lua/mmdhl"
HARNESS = Path(__file__).with_name("character_water.lua")
LOCAL_LUAJIT = Path(os.environ.get("LOCALAPPDATA", "")) / "Programs/LuaJIT/bin/luajit.exe"
LUAJIT = shutil.which("luajit") or (str(LOCAL_LUAJIT) if LOCAL_LUAJIT.is_file() else None)


@unittest.skipUnless(LUAJIT, "LuaJIT is not installed")
class CharacterWater(unittest.TestCase):
    def check_scenario(self, name):
        result = subprocess.run(
            [LUAJIT, str(HARNESS), name, FOLDER.as_posix()],
            capture_output=True, text=True, timeout=20, encoding="utf-8", errors="replace",
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("PASS " + name, result.stdout)

    def test_source_displacement_and_damping_in_still_water(self):
        self.check_scenario("float")

    def test_mass_edits_handoff_and_exact_restore(self):
        self.check_scenario("ownership")

    def test_contacts_static_load_and_no_submerged_refill(self):
        self.check_scenario("chest")

    def test_airway_hysteresis_interruption_and_rescue(self):
        self.check_scenario("exposure")

    def test_sleep_passive_terminal_and_npc_damage_veto(self):
        self.check_scenario("states")

    def test_snapshot_preserves_reserve_and_gulp_deadline(self):
        self.check_scenario("handoff")

    def test_placed_actor_and_frozen_picture_timers(self):
        self.check_scenario("pose")

    def test_branch_without_getter_only_corrects_descent(self):
        self.check_scenario("readonly")

    def test_support_direction_and_platform_motion(self):
        self.check_scenario("support")

    def test_rescue_bit_is_independent_of_pressure_and_coverage(self):
        self.check_scenario("airbits")

    def test_disposed_physics_references_are_not_compared(self):
        self.check_scenario("stale")

    def test_live_handoff_uses_elapsed_work_in_both_directions(self):
        self.check_scenario("toggle")

    def test_carrier_owner_survives_a_swap_and_expires_on_rebinding(self):
        self.check_scenario("binding")

    def test_active_only_swim_cost_ends_and_dry_support_allows_recovery(self):
        self.check_scenario("dry")

    def test_both_controllers_tire_once_and_stop_all_assist(self):
        self.check_scenario("motors")
