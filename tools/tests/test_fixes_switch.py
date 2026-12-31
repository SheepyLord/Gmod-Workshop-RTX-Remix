"""The RTX fixes across a change of renderer: fixes_switch_harness.lua under LuaJIT, the material files at both DirectX
levels, and the session settings. See test_fixes_switch.py.md."""
import os
from pathlib import Path
import re
import shutil
import subprocess
import unittest

REPO = Path(__file__).resolve().parents[2]
FIXES = REPO / 'packages/fixes/garrysmod/garrysmod'
LUA = FIXES / 'addons/remixbinary/lua'
MATERIALS = FIXES / 'addons/remixbinary/materials'
CONTROLLER = REPO / 'companion/nativeloader/lua/autorun/client/nativeloader_renderer.lua'
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'] if p.is_file()), None)


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class FixesSwitchTests(unittest.TestCase):
    def run_lua(self, scenario, *files):
        done = subprocess.run([LUAJIT, str(Path(__file__).with_name('fixes_switch_harness.lua')), scenario,
                               *(str(LUA / name) for name in files)],
                              cwd=REPO, capture_output=True, text=True, encoding='utf-8', errors='replace', timeout=60)
        self.assertEqual(done.returncode, 0, done.stdout + done.stderr)
        self.assertIn('PASS ' + scenario, done.stdout)

    def test_mirrors_follow_each_players_own_renderer(self):
        self.run_lua('mirrors', 'remixlua/sv/sv_remove_entities.lua')

    def test_spawn_icons_interrupt_tracing_without_choosing_a_renderer(self):
        code = r'''
        local actions, callbacks, deferred, interrupted, choices = {}, {}, {}, {}, 0
        local function ignore() end
        jit, halo = { arch = "x64" }, {}
        CreateClientConVar, FindMetaTable, DebugPrint = ignore, ignore, ignore
        cvars = { AddChangeCallback = ignore }
        concommand = { Add = function(key, fn) actions[key] = fn end }
        hook = { Add = function(event, _, fn) callbacks[event] = fn end, Remove = ignore }
        timer = {
            Create = function(key, _, _, fn) deferred[key] = fn end,
            Remove = function(key) deferred[key] = nil end,
            Exists = function(key) return deferred[key] ~= nil end,
        }
        NativeLoaderRenderer = { toggle = function() choices = choices + 1 end }
        RemixConfig = { SetRaytracing = function(on) interrupted[#interrupted + 1] = on end }
        dofile(arg[1])
        callbacks.SpawniconGenerated()
        callbacks.SpawniconGenerated()
        assert(#interrupted == 1 and not interrupted[1] and choices == 0)
        actions.rtx_toggle_raytracing()
        assert(choices == 1 and #interrupted == 1)
        NativeLoaderRasterActive = true
        for _, fn in pairs(deferred) do fn() end
        callbacks.SpawniconGenerated()
        assert(choices == 1 and #interrupted == 2 and interrupted[2])
        actions.rtx_toggle_raytracing()
        assert(choices == 2 and #interrupted == 2)
        '''
        result = subprocess.run([LUAJIT, '-', str(LUA / 'remixlua/cl/cl_rtx_misc.lua')], input=code,
                                text=True, capture_output=True, timeout=10)
        self.assertEqual(result.returncode, 0, result.stderr + result.stdout)

    def test_a_painted_sky_is_replaced_while_tracing_and_given_back_to_source(self):
        self.run_lua('sky', 'remixlua/sv/sv_skybox_fix.lua')

    def test_the_anchor_cube_is_drawn_for_remix_alone(self):
        self.run_lua('markers', 'remixlua/cl/cl_map_markers.lua')

    def test_weapon_materials_are_fixed_while_tracing_alone(self):
        self.run_lua('weapons', 'remixlua/cl/cl_fix_bft_materials.lua')

    def test_the_return_reads_the_files_of_the_weapon_in_hand_alone(self):
        self.run_lua('viewmodels', 'remixlua/cl/cl_fix_bft_materials.lua', 'remixlua/cl/cl_material_pipeline.lua',
                     'remixlua/cl/cl_viewmodel_materials.lua')

    def test_particle_materials_are_scanned_once_and_never_for_source(self):
        self.run_lua('particles', 'remixlua/cl/cl_rtx_material_fixer.lua')

    def test_sandbox_lamps_and_lights_shine_in_source(self):
        self.run_lua('lamps', 'entities/gmod_lamp.lua')
        self.run_lua('lights', 'entities/gmod_light.lua')

    def test_a_light_from_before_the_switch_shines_in_source(self):
        self.run_lua('projected', 'remixlua/cl/remixapi/wrappers/cl_remix_projectedtexture_wrapper.lua')

    def test_the_custom_renderers_rest_in_source(self):
        self.run_lua('renderers', 'remixlua/cl/customrender/render_core.lua', 'autorun/cl_rtx.lua')
        self.run_lua('progress', 'remixlua/cl/customrender/cl_build_progress.lua')

    def test_grass_reaches_as_far_as_before_while_tracing(self):
        self.run_lua('grass', 'autorun/cl_rtx.lua')


def tokens(text):
    text = re.sub(r'//[^\n]*', '', text)
    return [quoted if quoted or not plain else plain for quoted, plain in re.findall(r'"([^"]*)"|([^\s"{}]+|[{}])', text)]


def parse(text):
    """A material file as {shader, values}; a block's values are a dictionary."""
    words = iter(tokens(text))

    def block():
        out = {}
        for key in words:
            if key == '}':
                return out
            value = next(words)
            out[key.lower()] = block() if value == '{' else value
        return out
    shader = next(words)
    assert next(words) == '{'
    return shader, block()


def drawn(name, level):
    """What the engine takes of a material file at a DirectX level: the file's values and those of its block for the level.
    Then it asks the shader what to fall back to, and only if that names one does it look for a $fallbackmaterial
    (materialsystem.dll, 0xf9a9 to 0xfa73). The fixed shaders always name one; the generic ones that Source draws with
    name none from level 90 up."""
    shader, values = parse((MATERIALS / f'{name}.vmt').read_text(encoding='utf-8'))
    chosen = {k: v for k, v in values.items() if not isinstance(v, dict)}
    for key in ('<dx90', '>=dx90'):
        if isinstance(values.get(key), dict) and (level < 90) == (key == '<dx90'):
            chosen.update(values[key])
    if level < 90 and '$fallbackmaterial' in chosen:
        return drawn(chosen['$fallbackmaterial'], level)
    return shader, chosen


def proxies(name, level):
    """The scripts that run whenever the material is drawn. The engine looks in the level's block first and then in the
    file's own values (materialsystem.dll, 0xf570 and 0xf2b0), as the game's nature/toxicslime002a needs it to."""
    _, values = parse((MATERIALS / f'{name}.vmt').read_text(encoding='utf-8'))
    section = values.get('<dx90' if level < 90 else '>=dx90')
    return list((section if isinstance(section, dict) and 'proxies' in section else values).get('proxies', {}))


class MaterialFileTests(unittest.TestCase):
    # Path tracing asks for DirectX level 80, as on a device without shaders; Source for the card's own.
    def test_chrome_is_a_plain_texture_while_tracing_and_a_reflection_in_source(self):
        chrome = 'debug/env_cubemap_model'
        self.assertEqual(drawn(chrome, 80), ('VertexlitGeneric', {'$basetexture': chrome}))
        shader, values = drawn(chrome, 95)
        self.assertEqual((shader, values.get('$envmap'), values['$basetexture']), ('VertexlitGeneric', 'env_cubemap', 'vgui/black'))
        # The PBR converter reads the file as text and takes the first texture it finds.
        text = (MATERIALS / f'{chrome}.vmt').read_text(encoding='utf-8')
        self.assertEqual(re.search(r'\$basetexture"\s+"([^"]+)"', text)[1], chrome)

    def test_no_script_paints_the_sky_while_tracing(self):
        # gm_construct and gm_flatgrass keep the painted sky. It was 15 writes for each of its six sides in every frame.
        for side in ('bk', 'dn', 'ft', 'lf', 'rt', 'up'):
            name = 'skybox/painted' + side
            self.assertEqual(drawn(name, 80), ('g_sky', {'$basetexture': 'skybox/g_sky_baked_' + side, '$nofog': '1', '$ignorez': '1'}))
            self.assertEqual((proxies(name, 80), proxies(name, 95)), ([], ['skypaint']))
            self.assertEqual(drawn(name, 95)[1]['$startexture'], 'skybox/starfield')

    def test_the_coast_waters_underside_has_its_fallback(self):
        # The game's nature/water_coast01_beneath names it for levels below 90 and does not have it.
        self.assertEqual(drawn('nature/water_coast01_dx8', 80), drawn('rtx/water_beneath', 80))


class SessionSettingTests(unittest.TestCase):
    # The variables whose change makes the game load all materials again (materialsystem.dll, OverrideConfig), with the
    # value they have when nothing sets them.
    RELOADING = {'mat_specular': '1', 'mat_bumpmap': '1', 'mat_reducefillrate': '0', 'mat_softwarelighting': '0',
                 'r_flashlightdepthtexture': '1', 'r_waterforceexpensive': '0'}

    def setUp(self):
        text = (FIXES / 'cfg/autoexec.cfg').read_text(encoding='utf-8')
        self.session = dict(line.split()[:2] for line in text.splitlines() if re.match(r'[A-Za-z_0-9]+ \S+$', line))
        self.source = dict(re.findall(r'\{ "(\w+)", "([^"]*)" \}', CONTROLLER.read_text(encoding='utf-8')))

    def test_work_no_traced_frame_shows_is_off_and_source_gets_it_back(self):
        self.assertEqual(self.session.get('r_dynamiclighting'), '0')
        self.assertEqual(self.source.get('r_dynamiclighting'), '1')
        # The game's own default; its hardware file raises it for some cards.
        self.assertEqual(self.session.get('r_fastzreject'), '0')

    def test_a_model_brings_as_many_lights_as_before_the_switch(self):
        # The game's own is 4, lowered to what the device can do: that was 2 on a device without shaders.
        self.assertEqual(self.session.get('r_worldlights'), '2')

    def test_the_switch_changes_nothing_that_makes_the_game_reload_its_materials_once_more(self):
        self.assertIn('r_novis', self.source)
        for name, default in self.RELOADING.items():
            value = self.session.get(name, default)
            self.assertEqual(self.source.get(name, value), value, name)


if __name__ == '__main__':
    unittest.main()
