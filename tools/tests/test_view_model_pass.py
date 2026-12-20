"""ADR 0385: path tracing through the view models (the companion's nativeloader_view_model_pass.lua, run under LuaJIT by
view_model_pass_harness.lua, once per scenario), and its place beside the render guard."""
import os
from pathlib import Path
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
SCRIPT = REPO / 'companion/nativeloader/lua/autorun/client/nativeloader_view_model_pass.lua'
GUARD = REPO / 'companion/nativeloader/lua/autorun/_nativeloader_guard.lua'
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
] if p.is_file()), None)


class ViewModelPassSourceTests(unittest.TestCase):
    def test_the_render_guard_lists_it_as_the_packages_own(self):
        self.assertIn('lua/autorun/client/nativeloader_view_model_pass.lua',
                      GUARD.read_text(encoding='utf-8').splitlines())

    def test_the_guard_answers_what_it_refuses(self):
        guard = GUARD.read_text(encoding='utf-8')
        self.assertIn('function state.WouldRefuse(level)', guard)
        self.assertIn('local before = state.BeforeEvent and state.BeforeEvent[name]', guard)
        # ADR 0431: the event's arguments reach the step (the renderables events' third marks the 3D skybox pass).
        self.assertIn('if before then pcall(before, ...) end', guard)

    def test_rtx_starts_only(self):
        text = SCRIPT.read_text(encoding='utf-8')
        self.assertIn('if NativeLoaderRTXStart and not NativeLoaderRTXStart() then return end', text)

    def test_pass_through_calls_are_tail_calls(self):
        # The render guard names the Lua that called it two frames up: a call of this file's wrappers that is not a
        # tail call would make this file the caller and hide the add-on from the guard's own refusals.
        text = SCRIPT.read_text(encoding='utf-8')
        self.assertEqual(text.count('return fn(...)'), 3)
        self.assertNotIn('local result = fn(', text)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class ViewModelPassTests(unittest.TestCase):
    def run_case(self, scenario):
        done = subprocess.run([LUAJIT, str(Path(__file__).with_name('view_model_pass_harness.lua')), str(REPO), scenario],
                              capture_output=True, text=True, timeout=20)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertIn('PASS ' + scenario, done.stdout)

    def test_a_read_before_the_view_models_is_made_after_them(self):
        self.run_case('world-read')

    def test_reads_inside_the_view_model_pass_keep_their_order(self):
        self.run_case('view-reads-in-order')

    def test_a_render_target_bound_changes_nothing(self):
        self.run_case('target-bound')

    def test_2d_into_the_screen_inside_the_pass_is_left_out(self):
        self.run_case('view-2d-dropped')

    def test_2d_before_the_view_models_is_named(self):
        self.run_case('world-2d-named')

    def test_perspective_text_is_drawn(self):
        self.run_case('perspective-text')

    def test_nothing_changes_after_the_view_models(self):
        self.run_case('after-view-models')

    def test_what_the_guard_refuses_reaches_it_from_the_add_on(self):
        self.run_case('guard-refuses')

    def test_the_setting_turns_it_off(self):
        self.run_case('switch-off')

    def test_views_into_targets_do_not_close_the_window(self):
        self.run_case('target-views')

    def test_a_moved_power_of_two_read_answers_its_texture(self):
        self.run_case('power-of-two')

    def test_the_guards_dispatcher_closes_the_window_first(self):
        self.run_case('dispatcher-first')

    def test_a_frame_begins_once(self):
        self.run_case('same-frame-begin')

    def test_the_hud_closes_the_window(self):
        self.run_case('hud-closes')

    def test_post_render_makes_reads_left_over(self):
        self.run_case('post-render')

    def test_the_queue_is_bounded(self):
        self.run_case('bounded')

    def test_nothing_in_a_start_without_rtx(self):
        self.run_case('no-rtx')

    # ADR 0431: add-ons' 2D drawing in the 3D skybox pass, and the scene composited once it is drawn.
    def test_2d_and_3d2d_in_the_skybox_pass_are_left_out(self):
        self.run_case('sky-2d-dropped')

    def test_the_dispatcher_tells_the_skybox_pass_by_the_third_argument(self):
        self.run_case('sky-from-dispatcher')

    def test_2d_into_a_small_target_in_the_skybox_pass_is_drawn(self):
        self.run_case('sky-target')

    def test_the_scene_setting_turns_the_skybox_rule_off(self):
        self.run_case('sky-switch-off')

    def test_the_skybox_pass_ends_with_its_frame_and_before_the_view_models(self):
        self.run_case('sky-reset')

    def test_the_scene_is_composited_after_the_view_models(self):
        self.run_case('scene-composited')

    def test_the_scene_is_composited_once_a_frame(self):
        self.run_case('scene-once')

    def test_nothing_is_composited_while_vr_runs(self):
        self.run_case('scene-vr')

    def test_a_render_target_is_never_composited_into(self):
        self.run_case('scene-target')

    def test_the_scene_setting_turns_compositing_off(self):
        self.run_case('scene-switch-off')

    def test_moved_reads_come_before_the_composite(self):
        self.run_case('scene-after-reads')

    def test_a_draw_through_garrys_mods_draw_library_names_the_add_on(self):
        self.run_case('named-past-the-library')


if __name__ == '__main__':
    unittest.main()
