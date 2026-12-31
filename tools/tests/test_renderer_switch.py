"""Run the in-game renderer controller and its main menu script with a simulated game under LuaJIT, and the menu's page
under Node."""
import os
from pathlib import Path
import re
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
CONTROL = REPO / 'companion/nativeloader/lua/autorun/client/nativeloader_renderer.lua'
HARNESS = Path(__file__).with_name('renderer_switch_harness.lua')
INTENT = Path(__file__).with_name('character_renderer_harness.lua')
MENU = REPO / 'companion/nativeloader/lua/nativeloader/menu/renderer.lua'
MENU_HARNESS = Path(__file__).with_name('renderer_menu_harness.lua')
MENU_PAGE = Path(__file__).with_name('renderer_menu_page.js')
PROBES = REPO / 'tools/qa'
HALO = REPO / 'packages/remove-halo/Remove_halo/lua/autorun/client/removehalo.lua'
GUI = REPO / 'packages/fixes/garrysmod/garrysmod/addons/remixbinary/lua/remixlua/cl/cl_rtx_material_fixer.lua'
LOCAL = Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'
LUAJIT = shutil.which('luajit') or (str(LOCAL) if LOCAL.is_file() else None)
NODE = shutil.which('node')


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class RendererSwitchTests(unittest.TestCase):
    def run_cases(self, harness, script, cases, timeout=20):
        for case in cases:
            with self.subTest(case=case):
                done = subprocess.run([LUAJIT, str(harness), str(script), case], timeout=timeout,
                                      capture_output=True, text=True)
                self.assertEqual(0, done.returncode, done.stderr + done.stdout)
                self.assertIn('PASS ' + case, done.stdout)

    def test_the_menu_chooses_the_renderer_and_turns_msaa_off(self):
        self.run_cases(MENU_HARNESS, MENU, ('client', 'choice', 'game', 'old', 'state', 'msaa', 'source', 'lights',
                                            'refused', 'lost'))

    def test_halos_belong_to_the_source_shaders(self):
        code = r'''
        local drawn = {}
        halo = { Add = function(...) drawn[#drawn + 1] = select("#", ...) end }
        dofile(arg[1])
        halo.Add({}, 1, 2)
        NativeLoaderDX9Active = true
        halo.Add({}, 1, 2)
        NativeLoaderDX9Active = false
        halo.Add({}, 1, 2)
        assert(#drawn == 1 and drawn[1] == 3)
        -- Nothing of the wrapper in a start without RTX.
        local stock = function() end
        halo.Add, NativeLoaderRTXStart = stock, function() return false end
        dofile(arg[1])
        assert(halo.Add == stock)
        '''
        result = subprocess.run([LUAJIT, '-', str(HALO)], input=code, text=True, capture_output=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)

    def test_gui_backing_is_restored_without_repeating_the_material_scan(self):
        # Keep the actual material names and callbacks in the production file.
        # A missing backing leaves the console text visible over the live scene.
        code = r'''
        CLIENT = true
        local callbacks, config, textures, scans = {}, {}, {}, 0
        hook = { Add = function(event, id, fn) callbacks[event] = fn end }
        concommand = { Add = function() end }
        file = { Find = function() scans = scans + 1 return {}, {} end }
        function CreateClientConVar(name) config[name] = true end
        function GetConVar(name) return { GetBool = function() return config[name] end } end
        function Material(name)
            return {
                GetTexture = function() return name == "rtx/guiwhite" and "solid" or "error" end,
                SetTexture = function(_, key, value)
                    assert(key == "$basetexture")
                    textures[name] = value
                end,
            }
        end
        dofile(arg[1])
        callbacks.InitPostEntity()
        assert(scans > 0 and textures["vgui/white"] == "solid")
        local start = scans
        textures = {}
        callbacks.NativeLoaderRendererChanged(false)
        assert(not next(textures))
        callbacks.NativeLoaderRendererChanged(true)
        assert(textures["vgui/white"] == "solid" and textures["!VGUI_White"] == "solid")
        assert(textures["vgui/white_additive"] == "solid" and textures["vgui/black"] == "solid")
        config.rtx_fixgui = false
        textures = {}
        callbacks.NativeLoaderRendererChanged(false)
        callbacks.NativeLoaderRendererChanged(true)
        assert(not next(textures) and scans == start)
        '''
        result = subprocess.run([LUAJIT, '-', str(GUI)], input=code, text=True, capture_output=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)

    def test_overlay_and_spawn_menu_share_one_controller(self):
        self.run_cases(INTENT, CONTROL, (
            'idle', 'mixed', 'rapid', 'race', 'poster', 'server', 'map', 'launch', 'startup', 'missing', 'fixed', 'vr',
            'frame', 'covered', 'rtxfail', 'sourcefail', 'nosubmit', 'noreturn', 'refused', 'refusedback',
            'unavailable', 'unavailableback', 'replay', 'replayback', 'confirmrace', 'replayrace',
            'replayraceback', 'replayraceguest', 'replayraceguestback'))

    def test_switch(self):
        self.run_cases(HARNESS, CONTROL, (
            'vanilla', 'old', 'idle', 'msaa', 'profiles', 'launch', 'launch-cancel', 'map', 'next-map', 'new-game',
            'copy', 'copy-alone', 'normal', 'own', 'rapid', 'shutdown', 'queued', 'busy', 'sm3', 'guard-light', 'reversed', 'reenter',
            'turnaround', 'timings', 'dx9', 'leaving',
            'agency', 'agency-leave', 'agency-stock', 'agency-other', 'agency-replaced', 'agency-changed',
            'tags', 'tags-flat', 'tags-expired', 'tags-paused', 'tags-leave', 'tags-error', 'tags-unrelated',
            'remaster', 'remaster-tags', 'remaster-early', 'remaster-launch', 'remaster-stuck',
            'remaster-reload', 'remaster-reload-gap', 'remaster-reload-stuck', 'remaster-guest', 'remaster-guest-pack',
            'writes', 'writes-older', 'writes-error', 'covered', 'taken', 'freeze-click', 'card', 'card-other', 'card-none',
            'server', 'server-host', 'server-launch', 'server-stuck', 'server-leave',
            'server-mirror', 'server-unmodified'))

    def test_the_in_game_probes_can_pass_and_can_fail(self):
        def run(probe, *fault):
            done = subprocess.run([LUAJIT, str(HARNESS), str(CONTROL), 'probe', str(PROBES / probe), *fault],
                                  timeout=30, capture_output=True, text=True)
            self.assertEqual(0, done.returncode, done.stderr + done.stdout)
            self.assertIn('NL_SHOT_DONE', done.stdout)
            return done.stdout

        for probe, mark, faults in (
                ('renderer_reversal_probe.lua', 'NL_REVERSAL', ('water', 'setting', 'materials', 'dx9')),
                ('renderer_switch_probe.lua', 'NL_RASTER', ('water', 'setting', 'materials', 'dx9', 'msaa', 'support', 'writes', 'stale'))):
            with self.subTest(probe=probe):
                out = run(probe)
                self.assertIn(mark + '_PASS', out)
                self.assertNotIn(mark + '_FAIL', out)
                self.assertIn('PASS probe', out)
            for fault in faults:
                with self.subTest(probe=probe, fault=fault):
                    out = run(probe, fault)
                    self.assertIn(mark + '_FAIL', out)
                    self.assertNotIn(mark + '_PASS', out)

    def test_the_panel_names_the_controllers_pause(self):
        pause = re.search(r'(?m)^local PAUSE = (\d+)$', CONTROL.read_text(encoding='utf-8')).group(1)
        panel = (CONTROL.parent / 'nativeloader_menu.lua').read_text(encoding='utf-8')
        self.assertIn(f"there are {pause} seconds between two switches", panel)


@unittest.skipUnless(NODE, 'Node.js is not installed')
class RendererMenuPageTests(unittest.TestCase):
    def test_the_panel_keeps_clear_of_everything_on_the_home_page(self):
        done = subprocess.run([NODE, str(MENU_PAGE), str(MENU)], capture_output=True, text=True, timeout=20)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        for name in ('place', 'moves', 'links', 'crowded', 'buttons', 'home', 'restart'):
            self.assertIn('PASS ' + name, done.stdout)


if __name__ == '__main__':
    unittest.main()
