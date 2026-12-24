"""Exercise the complete self-contained early renderer guard under LuaJIT."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
GUARD = REPO / "companion/nativeloader/lua/autorun/_nativeloader_guard.lua"
LUAJIT = shutil.which("luajit") or next((str(p) for p in [
    Path(os.environ.get("LOCALAPPDATA", "")) / "Programs/LuaJIT/bin/luajit.exe"
] if p.is_file()), None)


@unittest.skipUnless(LUAJIT, "LuaJIT is not installed")
class RenderGuardTests(unittest.TestCase):
    def run_case(self, scenario):
        done = subprocess.run([LUAJIT, str(Path(__file__).with_name("render_guard_harness.lua")),
                               str(GUARD), scenario], cwd=REPO, capture_output=True,
                              encoding="utf-8", errors="replace", timeout=20)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertIn("PASS " + scenario, done.stdout)

    def test_idempotent_early_and_autorun_install_preserves_existing_behavior(self):
        self.run_case("install")

    def test_dupe_camera_aliases_virtual_scopes_and_mismatched_closers(self):
        self.run_case("camera_aliases")

    def test_effect_observer_preserves_guard_policy_and_original_caller(self):
        self.run_case("effect_observer")

    def test_raster_previews_restore_each_original_submaterial_even_on_error(self):
        self.run_case("preview_materials")
        self.run_case("preview_late")

    def test_the_early_view_loads_the_engine_guard_and_ends_its_watch(self):
        # R23 (ADR 0130): on a remote server this is the only companion code the client realm runs.
        self.run_case("engine_guard")

    def test_the_directx_level_prelude_is_included_where_the_client_module_did_not_run_it(self):
        # ADR 0246: a local game's early view and a remote server's late route; never twice.
        for scenario in ("dxlevel_fallback", "dxlevel_multiplayer", "dxlevel_present"):
            with self.subTest(scenario=scenario):
                self.run_case(scenario)

    def test_local_rtx_start_without_the_early_view_installs_from_the_autorun(self):
        self.run_case("autorun")

    def test_private_verified_multiplayer_environment_protects_only_owned_callbacks(self):
        self.run_case("verified_multiplayer")

    def test_multiplayer_owned_callbacks_remain_protected_through_a_cached_original_dispatcher(self):
        self.run_case("cached_multiplayer")

    def test_global_or_inherited_multiplayer_marker_is_not_installation_proof(self):
        self.run_case("inherited_proof")

    def test_a_served_initializer_or_an_rtx_off_start_installs_nothing(self):
        for scenario in ("remote_initializer", "inactive_start"):
            with self.subTest(scenario=scenario):
                self.run_case(scenario)

    def test_server_and_menu_realms_do_not_install_or_send_the_client_guard(self):
        for scenario in ("realm_server", "realm_menu"):
            with self.subTest(scenario=scenario):
                self.run_case(scenario)

    def test_console_and_typed_convar_pin_boundaries(self):
        self.run_case("pins")

    def test_model_reload_is_refused_in_a_game_this_process_hosts(self):
        # ADR 0338: wOS DynaBase's client r_flushlod freed the collision data of gm_gmall_2's ragdolls in single player.
        self.run_case("model_reload")

    def test_server_refuses_a_model_reload_once_the_map_runs(self):
        # ADR 0338: the server half. Before InitPostEntity a flush passes (DynaBase's own at its start); after it, a
        # flush from Lua is left out on every route and the add-on is named once; a dedicated server and a start
        # without RTX leave the file inert.
        server = REPO / "companion/nativeloader/lua/autorun/server/nativeloader_model_reload.lua"
        script = r"""
local file, dedicated, rtx = ...
local function run(isDedicated, isRTX)
  local issued, messages, hooks = {}, {}, {}
  SERVER = true
  game = {IsDedicated = function() return isDedicated end,
          ConsoleCommand = function(text) issued[#issued + 1] = text end}
  NativeLoaderRTXStart = function() return isRTX end
  RunConsoleCommand = function(name, ...) issued[#issued + 1] = name end
  MsgN = function(text) messages[#messages + 1] = text end
  isfunction = function(f) return type(f) == "function" end
  hook = {Add = function(event, id, fn) hooks[event] = fn end}
  dofile(file)
  return issued, messages, hooks
end
local issued, messages, hooks = run(false, true)
local addon = assert(loadstring('RunConsoleCommand("r_flushlod")', "@lua/wos/dynabase/core/sh_core.lua"))
addon()
assert(#issued == 1, "a flush before the map's objects exist passes")
hooks.InitPostEntity()
addon() addon()
game.ConsoleCommand("echo a;r_flushlod\n")
RunConsoleCommand("R_FLUSHLOD")
assert(#issued == 1, "no flush once the map runs: " .. #issued)
assert(#messages == 3, "one line per call site: " .. #messages)
assert(messages[1]:find("lua/wos/dynabase/core/sh_core.lua", 1, true), messages[1])
RunConsoleCommand("ordinary") game.ConsoleCommand("echo r_flushlodx")
assert(#issued == 3, "other commands pass")
local issued2 = run(true, true) RunConsoleCommand("r_flushlod")
assert(#issued2 == 1, "a dedicated server leaves it alone")
local issued3, _, hooks3 = run(false, false) assert(hooks3.InitPostEntity == nil, "inert without RTX")
print("PASS server")
"""
        done = subprocess.run([LUAJIT, "-", str(server)], input=script, cwd=REPO, capture_output=True,
                              encoding="utf-8", errors="replace", timeout=20)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertIn("PASS server", done.stdout)

    def test_native_console_and_material_strings_reject_embedded_nul(self):
        self.run_case("native_nul")

    def test_native_enum_snapshot_reserved_targets_and_normal_texture_controls(self):
        self.run_case("targets")

    def test_depth_only_colour_targets_and_refused_base_textures(self):
        self.run_case("hud_composite")

    def test_periodic_read_backs_repeated_font_definitions_and_slow_render_callbacks(self):
        # R28 (ADR 0143): what lagged the game in GitHub issue 2, and what else was measured to.
        self.run_case("cost_safeguards")

    def test_known_unsupported_shader_depth_and_mrt_paths(self):
        self.run_case("shaders")

    def test_minemods_not_ready_line_stays_off_screen_only_while_the_guard_refused_its_probe(self):
        # GitHub issue 5 (ADR 0210): "Default texture pack is not ready: resource_sampling_unsupported:[[0,0,0],...]".
        for scenario in ("minemod_notice", "minemod_notice_multiplayer"):
            with self.subTest(scenario=scenario):
                self.run_case(scenario)

    def test_the_guard_takes_its_place_in_dlibs_hook_library(self):
        # The Workshop report of 2026-11-21: with DLib (Workshop 1153306104), which takes the hook library over after
        # the early guard, MineMod's line was back, and the guard's effect skips, depth pass refusal and protected
        # calls were gone. The early route, and the late multiplayer route where DLib came first.
        for scenario in ("dlib_hooks", "dlib_hooks_multiplayer"):
            with self.subTest(scenario=scenario):
                self.run_case(scenario)

    def test_the_guard_works_inside_ulibs_hook_library(self):
        # ULib (ULX's library, Workshop 557962238) writes its own hook library over the hook table's fields from its
        # client autorun, after the early guard, so the guard's dispatcher and registration filter were never called
        # again. The early route, and the late multiplayer route where ULib came first; ULib's priorities and monitors
        # stay, hook.Call stays ULib's.
        for scenario in ("ulib_hooks", "ulib_hooks_multiplayer"):
            with self.subTest(scenario=scenario):
                self.run_case(scenario)

    def test_nested_views_are_bounded_but_sequential_views_remain(self):
        self.run_case("views")

    def test_errors_are_reported_and_only_repeated_failures_quarantine_hooks(self):
        self.run_case("hooks")

    def test_refusal_floods_do_not_hide_error_records(self):
        self.run_case("report_caps")

    def test_only_owned_extra_stacks_are_restored_without_guessing_depth_or_mesh(self):
        self.run_case("cleanup")

    def test_caller_ownership_and_completed_cross_callback_scope_balance(self):
        self.run_case("stack_ownership")

    def test_successful_nested_work_unwinds_once_when_its_parent_fails(self):
        self.run_case("nested_cleanup")

    def test_scopes_leaked_outside_protected_callbacks_never_exhaust_the_stack_limit(self):
        for scenario in ("leaks", "prerender_boundary"):
            with self.subTest(scenario=scenario):
                self.run_case(scenario)

    def test_hot_paths_skip_switch_reads_target_queries_and_repeated_shader_lookups(self):
        self.run_case("hot_paths")

    def test_callbacks_that_end_out_of_order_never_make_the_guard_walk_in_a_circle(self):
        for scenario in ("late_finish", "late_finish_twice"):
            with self.subTest(scenario=scenario):
                self.run_case(scenario)

    def test_the_effect_observer_hears_of_every_change_of_a_materials_kind(self):
        self.run_case("material_changed")

    def test_a_frame_of_a_thousand_drawing_calls_is_drawn_whole(self):
        self.run_case("hud_bench")

    def test_material_draw_boundaries_and_capabilities(self):
        self.run_case("i18_draws")
        self.run_case("i18_notice_cap")

    def test_draws_follow_their_material_domain_and_bundled_caller(self):
        self.run_case("i18_domains")

    def test_refusals_end_with_the_callback(self):
        for scenario in ("i18_scope_stock", "i18_scope_dlib", "i18_scope_ulib", "i18_scope_dlib_late", "i18_scope_ulib_late"):
            with self.subTest(scenario=scenario):
                self.run_case(scenario)

    def test_the_r55_reversed_snow_exception_is_specific_to_the_draw(self):
        self.run_case("i18_cpu_exception")

    def test_sky_draws_and_notices_in_each_hook_library(self):
        for scenario in ("i18_sky", "i18_dlib", "i18_ulib", "i18_dlib_late", "i18_ulib_late"):
            with self.subTest(scenario=scenario):
                self.run_case(scenario)

    def test_normal_mesh_draw_overhead(self):
        self.run_case("i18_bench")

    def test_timers_and_cvar_callbacks_keep_arguments_and_off_switch(self):
        self.run_case("callbacks")

    def test_disabled_guard_passes_through_without_policy_rejection(self):
        self.run_case("off")

    def test_absent_verified_early_rtx_proof_performs_no_mutation(self):
        self.run_case("no_proof")
