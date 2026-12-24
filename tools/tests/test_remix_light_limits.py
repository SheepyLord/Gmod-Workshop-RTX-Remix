"""Review findings 13, 14 and 22: the RTX fixes' Remix lights and sky editor took networked values unchecked, the six
RT light tools ignored sandbox's spawn limits, owner and cleanup, and the sky editor was spawnable by anyone with an
unclamped dupe. Runs the shipped Lua under remix_light_limits_harness.lua, one scenario per LuaJIT process."""
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parent))
from test_glass_map import glua_to_lua, luajit  # noqa: E402  (GLua's !, !=, // and continue to plain Lua; the LuaJIT found)

REPO = Path(__file__).resolve().parents[2]
LUA = REPO / 'packages/fixes/garrysmod/garrysmod/addons/remixbinary/lua'
HARNESS = REPO / 'tools/tests/remix_light_limits_harness.lua'
# The harness's short name for each shipped file it loads.
FILES = {
    'rt_shared.lua': 'entities/remix_rt_light/shared.lua',
    'rt_init.lua': 'entities/remix_rt_light/init.lua',
    'rt_cl_init.lua': 'entities/remix_rt_light/cl_init.lua',
    'sky_shared.lua': 'entities/remix_sky_editor/shared.lua',
    'sky_init.lua': 'entities/remix_sky_editor/init.lua',
    'sky_cl_init.lua': 'entities/remix_sky_editor/cl_init.lua',
    'sv_rtx.lua': 'autorun/sv_rtx.lua',
    'light_wrapper.lua': 'remixlua/cl/remixapi/wrappers/cl_remix_light_wrapper.lua',
    'pt_wrapper.lua': 'remixlua/cl/remixapi/wrappers/cl_remix_projectedtexture_wrapper.lua',
    **{f'stool_{kind}.lua': f'weapons/gmod_tool/stools/remix_rt_light_{kind}.lua'
       for kind in ('sphere', 'rect', 'disk', 'cylinder', 'distant', 'bonemerge')},
}


@unittest.skipUnless(luajit(), 'LuaJIT is not installed')
class RemixLightLimitTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        scratch = REPO / 'out/tmp'
        scratch.mkdir(parents=True, exist_ok=True)
        cls.folder = tempfile.TemporaryDirectory(prefix='remix-light-limits-', dir=scratch)
        for short, path in FILES.items():
            text = (LUA / path).read_text(encoding='utf-8')
            (Path(cls.folder.name) / short).write_text(glua_to_lua(text), encoding='utf-8')

    @classmethod
    def tearDownClass(cls):
        cls.folder.cleanup()

    def run_lua(self, scenario):
        result = subprocess.run([luajit(), str(HARNESS), scenario, self.folder.name], cwd=REPO, capture_output=True,
                                encoding='utf-8', errors='replace', timeout=120)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS ' + scenario, result.stdout)

    def test_light_tools_apply_the_spawn_policy_and_the_limits(self):
        self.run_lua('stools')

    def test_dupes_the_editor_and_the_spawn_message_keep_the_limits(self):
        self.run_lua('apply')

    def test_a_label_is_a_few_draws(self):
        self.run_lua('labels')

    def test_sky_editor_is_admin_only_and_clamped(self):
        self.run_lua('sky')

    def test_clients_hand_the_remix_api_finite_values(self):
        self.run_lua('client')

    def test_a_distant_light_mutes_the_sun_for_the_session_only(self):
        # A distant RT light had written 0 into the player's archived map-light Brightness and put it back later; a
        # crash in between left the map's sun dark for good. Now a session-only mute through Light2RTX.SetEnvMuted.
        self.run_lua('distant_sun')

    def test_a_light_tells_remix_only_what_changed(self):
        self.run_lua('think')

    def test_the_map_lights_read_the_sun_brightness_through_the_mute(self):
        text = (LUA / 'remixlua/cl/remixapi/wrappers/cl_remix_api_map_lights.lua').read_text(encoding='utf-8')
        self.assertEqual(text.count('env_brightness_mult:GetFloat()'), 1, 'only envBrightnessMult reads the setting')
        self.assertIn('if next(envMuters) ~= nil then return 0 end', text)
        self.assertGreaterEqual(text.count('envBrightnessMult()'), 3)
        mute = text.split('function Light2RTX.SetEnvMuted(key, muted)', 1)[1].split('\nend', 1)[0]
        self.assertIn('if (next(envMuters) ~= nil) ~= was then updateAllOfKind("env") end', mute)
        self.assertNotIn('RunConsoleCommand', mute)
        rt = (LUA / 'entities/remix_rt_light/cl_init.lua').read_text(encoding='utf-8')
        self.assertNotIn('RunConsoleCommand("rtx_api_map_lights_env_brightness_mult"', rt)
        self.assertNotIn('RunConsoleCommand(ENV_BRIGHTNESS_CVAR', rt)

    def test_the_map_lights_survive_traces_that_answer_nil(self):
        # Garry's Mod's dev branch (build 27327625, 2026-12-17) answered util.TraceHull with nil for a while after a
        # map's start: the first pass stopped at its first light ("attempt to index local 'trace'") and the map kept
        # none of its lights. Every trace goes through helpers that read nil as no hit; the first pass waits for traces.
        text = (LUA / 'remixlua/cl/remixapi/wrappers/cl_remix_api_map_lights.lua').read_text(encoding='utf-8')
        start = text.index('local TRACE_NO_HIT')
        end = text.index('\nend', text.index('local function tracesAnswer')) + len('\nend')
        helpers, outside = text[start:end], text[:start] + text[end:]
        self.assertNotIn('util.TraceHull(', outside)
        self.assertNotIn('util.TraceLine(', outside)
        self.assertEqual((outside.count('traceHull({'), outside.count('traceLine({')), (3, 4))
        auto = text[text.index('"rtx_api_map_lights_AutoProcess"'):]
        self.assertLess(auto.index('tracesAnswer('), auto.index('lastSpawnedMap = map'))
        script = Path(self.folder.name) / 'trace_helpers.lua'
        script.write_text('\n'.join([
            'local TRACE_MASK_SOLID = 1',
            'local mt = {} mt.__add = function(a, b) return setmetatable({x = a.x + b.x, y = a.y + b.y, z = a.z + b.z}, mt) end',
            'function Vector(x, y, z) return setmetatable({x = x, y = y, z = z}, mt) end',
            'util = {TraceHull = function() return nil end, TraceLine = function() return nil end}',
            helpers,
            'local t = traceHull({}) assert(t.Hit == false and t.Fraction == 1 and t.StartSolid == false and t.AllSolid == false)',
            'assert(traceLine({}).Hit == false and traceLine({}).Fraction == 1)',
            'assert(tracesAnswer(Vector(0, 0, 0)) == false)',
            'util.TraceHull = function() return {Hit = true, StartSolid = true, Fraction = 0} end',
            'util.TraceLine = function() return {Hit = false, Fraction = 1} end',
            'assert(traceHull({}).StartSolid == true)',
            'assert(tracesAnswer(Vector(0, 0, 0)) == true)',
            'util.TraceLine = function() return nil end',
            'assert(tracesAnswer(Vector(0, 0, 0)) == false)',
            'print("PASS trace_helpers")',
        ]), encoding='utf-8')
        result = subprocess.run([luajit(), str(script)], cwd=REPO, capture_output=True, encoding='utf-8',
                                errors='replace', timeout=60)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn('PASS trace_helpers', result.stdout)


if __name__ == '__main__':
    unittest.main()
