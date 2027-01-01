"""No hook of ours returns a value by accident.

The first hook that returns anything but nil ends the call: no other add-on's hook for that event runs after it, and neither
does the gamemode's own function. On 2026-12-23 a listing's `return` in an InitPostEntity hook did that to everybody. The
check reads LuaJIT's bytecode (lua_bytecode.py), so it sees every path of every hook, and what a hook hands on with
`return other()`."""
from pathlib import Path
import tempfile
import unittest

from lua_bytecode import LUAJIT, REPO, Functions, arguments, follow, lua_files, read, short, variable

# Events whose answer the game or the gamemode reads: a hook may return there.
MEANT = set('''
AcceptInput AdjustMouseSensitivity AllowPlayerPickup CalcMainActivity CalcVehicleView CalcView CalcViewModelView CanDrive CanEditVariable CanExitVehicle
CanPlayerEnterVehicle CanPlayerSuicide CanPlayerUnfreeze CanProperty CanTool CanUndo ChatText CheckPassword ContextMenuEnabled ContextMenuOpen CreateMove
DoAnimationEvent DrawPhysgunBeam EntityEmitSound EntityFireBullets EntityKeyValue EntityTakeDamage FinishMove GUIMousePressed GUIMouseReleased
GetFallDamage GetMotionBlurValues GetTeamColor GravGunPickupAllowed GravGunPunt HUDShouldDraw HandlePlayerLanding InputMouseApply Move OnContextMenuOpen
OnPauseMenuShow OnPhysgunFreeze OnPhysgunReload OnPlayerChat OnSpawnMenuOpen OnUndo PhysgunPickup PlayerBindPress PlayerButtonDown PlayerButtonUp
PlayerCanHearPlayersVoice PlayerCanJoinTeam PlayerCanPickupItem PlayerCanPickupWeapon PlayerCanSeePlayersChat PlayerCheckLimit PlayerDeathSound
PlayerDeathThink PlayerFootstep PlayerGiveSWEP PlayerLoadout PlayerNoClip PlayerSay PlayerSelectSpawn PlayerSetHandsModel PlayerSetModel
PlayerShouldTakeDamage PlayerSpawnEffect PlayerSpawnNPC PlayerSpawnObject PlayerSpawnProp PlayerSpawnRagdoll PlayerSpawnSENT PlayerSpawnSWEP
PlayerSpawnVehicle PlayerSpray PlayerStartVoice PlayerSwitchFlashlight PlayerSwitchWeapon PlayerTraceAttack PlayerUse PreDrawEffects PreDrawHUD
PreDrawOpaqueRenderables PreDrawPlayerHands PreDrawSkyBox PreDrawTranslucentRenderables PreDrawViewModel PreDrawViewModels PrePlayerDraw
PreRegisterSENT PreRegisterSWEP PreRegisterTOOL PreventScreenClicks RenderScene ScaleNPCDamage ScalePlayerDamage ScoreboardHide ScoreboardShow
SetupMove SetupSkyboxFog SetupWorldFog ShouldCollide ShouldDrawLocalPlayer SpawnMenuEnabled SpawnMenuOpen StartCommand TranslateActivity
UpdateAnimation VehicleMove'''.split())
# Events that only tell something. Listed so that a helper of ours that registers a hook (an event's name and a function) is seen too.
TOLD = set('''
AddToolMenuCategories AddToolMenuTabs CreateEntityRagdoll EntityRemoved GameContentChanged GravGunOnDropped GravGunOnPickedUp HUDPaint
HUDPaintBackground InitPostEntity Initialize KeyPress KeyRelease NotifyShouldTransmit OnEntityCreated OnNPCKilled OnReloaded OnScreenSizeChanged
PhysgunDrop PlayerDeath PlayerDisconnected PlayerEnteredVehicle PlayerInitialSpawn PlayerLeaveVehicle PlayerPostThink PlayerSpawn PlayerTick
PopulateContent PopulateMenuBar PopulatePropMenu PopulateSpawnmenu PopulateToolMenu PostCleanupMap PostDraw2DSkyBox PostDrawEffects PostDrawHUD
PostDrawOpaqueRenderables PostDrawPlayerHands PostDrawSkyBox PostDrawTranslucentRenderables PostDrawViewModel PostEntityTakeDamage
PostGamemodeLoaded PostPlayerDraw PostRender PreCleanupMap PreDrawHalos PreGamemodeLoaded PreRender PropBreak RenderScreenspaceEffects ShutDown
SpawnmenuIconMenuOpen Think Tick'''.split())
# Hooks that answer on purpose, or whose answer the check cannot follow: '<file under lua/>:<event>', with the reason ('?': the
# event's name is a variable there).
KNOWN = {
    'autorun/nativeloader_sky.lua:NativeLoaderSkyOwner': 'the guest may have the only copy of the Modern House sky',
    'autorun/client/nativeloader_menu.lua:NativeLoaderRemixFogOverride': 'our own question: whether a fog preset is active',
    'autorun/client/nativeloader_menu.lua:NativeLoaderRemixFogValues': "our own question: the preset's values",
    'autorun/poolrooms_rtx.lua:RTXWater_MapProfile': "RTX Water's question: this map's water profile",
    'dynamic_toolgun_screen/cl_compat.lua:DTScreen_IgnoreFire': "the toolgun screen's question: whether a shot counts",
    'mmd_vmd_npc/cl_camera.lua:RTXFlashlightHidden': "the fixes' question: whether the flashlight is out of the shot",
    'mmdhl/active_eeer.lua:?': "stands in for EEER's own hook and hands on what it answers",
    'mmdhl/life_sound.lua:RTXWater_HitTaken': 'RTX Water asks whether this listener already played the matching splash',
    'mmdhl/life_eeer.lua:?': "stands in for EEER's own hook and hands on what it answers",
    'mmdhl/life_eeer.lua:EEERInjuryVoiceShouldPlay': "the Workshop voice add-on's question: whether it speaks for a character that has a voice of its own",
    'mmdhl/file_access.lua:MMDHL.RequestUserFile': "the Hotloader's question: whether it took the request",
    'nlvr/core/sh_modules.lua:?': "registers the VR modules' hooks and hands on what they answer; each of them is checked where it is written",
    'nlvr/modules/cl_tools_beam.lua:?': "a module's own hook, handed on",
    'nlvr/modules/cl_weapons.lua:?': "a module's own hook, handed on",
    'nlvr/modules/sv_weapons.lua:?': "a module's own hook, handed on",
    'rtx_water/sh_stand.lua:MMDHLActiveCanTake': "the Hotloader's question: whether the physics gun may take somebody who stands on the water",
    'rtx_water/cl_under.lua:NativeLoaderBloodImpact': "the companion's question (blood_impacts.lua): whether the blood was drawn under water",
    'remixlua/cl/customrender/render_core.lua:?': 'runs the hooks registered with it and hands on their first answer; each of them is checked where it is written',
    'remixlua/cl/remixapi/wrappers/cl_remix_api_map_lights.lua:PhysgunDrop': "only for the light's own prop, which nobody else handles",
}


def fetched(file, known, function, at):
    """The functions a tail call can mean when its function was fetched before a jump: on the same line, into the same register."""
    register, last = function.code[at][1], None
    for other, (op, a, b, c, d), held in follow(file, function):
        if a == register and function.lines[other] == function.lines[at] and op in ('UGET', 'GGET', 'TGETS'):
            value = {'UGET': lambda: ('variable', variable(*file.owner(function, d), function.names[d])), 'GGET': lambda: ('global', function.constants[d]),
                     'TGETS': lambda: ('field', None, function.constants[c])}[op]()
            last = known.of(value) or last
    return last


def answers(file, known, function, seen=None):
    """The lines where a function returns something, its tail calls followed as far as they are known."""
    seen = set() if seen is None else seen
    if id(function) in seen:
        return set()
    seen.add(id(function))
    lines = set()
    for at, (op, a, b, c, d), held in follow(file, function):
        if op in ('RET1', 'RET', 'RETM'):
            if op == 'RETM' or any(held.get(r) != ('nil',) for r in range(a, a + d - 1)):
                lines.add(function.lines[at])
        elif op in ('CALLT', 'CALLMT'):
            inner = known.of(held.get(a)) if held.get(a) else fetched(file, known, function, at)
            if inner is None:
                lines.add(function.lines[at])
            for f in inner or ():
                lines |= answers(file, known, f, seen)
    return lines


def returning_hooks(path, file, shift):
    """({'<file>:<event>': lines of the hook that return something}, how many hooks were looked at)."""
    known, found, count = Functions(file), {}, 0
    for f in file.functions:
        for at, entry, held in follow(file, f):
            if not entry[0].startswith('CALL'):
                continue
            called, given = held.get(entry[1]), arguments(entry, held, shift)
            texts = [v[1] for v in given if v and v[0] == 'text']
            event = next((t for t in texts if t in MEANT or t in TOLD), None)
            hook_add = called == ('field', ('global', 'hook'), 'Add')
            if not hook_add and (event is None or called and called[-1] == 'Remove' or not any(v and v[0] == 'function' for v in given)):
                continue
            event = event or (texts[0] if len(texts) > 1 else '?')
            count += 1
            if event in MEANT:
                continue
            for function in next((fs for v in reversed(given) if (fs := known.of(v)) is not None), ()):
                if lines := answers(file, known, function):
                    found.setdefault(f'{short(path)}:{event}', set()).update(lines)
    return found, count


def check(paths):
    files, refused, shift = read(paths)
    found, count = {}, 0
    for path, file in files.items():
        hooks, n = returning_hooks(path, file, shift)
        found.update(hooks)
        count += n
    return found, count, {short(path): why for path, why in refused.items()}


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class HookReturnsTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.paths = list(lua_files())
        cls.found, cls.count, cls.refused = check(cls.paths)

    def test_no_hook_returns_a_value_by_accident(self):
        new = {hook: sorted(lines) for hook, lines in self.found.items() if hook not in KNOWN}
        self.assertEqual(new, {}, "end the hook without a value (the numbers are the returning lines), or name it in KNOWN with the reason")

    def test_every_file_is_read(self):
        self.assertEqual(self.refused, {})
        self.assertGreater(len(self.paths), 300)
        self.assertGreater(self.count, 600)

    def test_the_known_ones_are_still_there(self):
        self.assertEqual([hook for hook in KNOWN if hook not in self.found], [], 'take it out of KNOWN')

    def test_the_check_finds_the_fault(self):
        cases = {
            # The Hotloader's first listing as it was on 2026-12-23, and what else must be seen.
            'listing': ("local list={}\nlocal function rows() list=list or {} return list end\nhook.Add('InitPostEntity','x',function() return rows() end)\n", {'InitPostEntity'}),
            'value': ("hook.Add('Think','x',function() if GetConVar('a'):GetBool() then return true end end)\n", {'Think'}),
            'named': ("local M={}\nfunction M.Tick() return 1 end\nhook.Add('Tick','x',M.Tick)\n", {'Tick'}),
            'later': ("local step\nhook.Add('PreRender','x',function() step() return step end)\nstep=function() end\n", {'PreRender'}),
            'helper': ("local function on(event,fn) hook.Add(event,'x',fn) end\non('HUDPaint',function() return false end)\n", {'HUDPaint'}),
            'unknown': ("hook.Add('ShutDown','x',function() return save() end)\n", {'ShutDown'}),
            # Fine: nothing, nil, an event that asks, a tail call to a function that gives nothing.
            'nothing': ("hook.Add('Think','x',function() if a then return end b() end)\n", set()),
            'nil': ("hook.Add('Think','x',function() return nil end)\n", set()),
            'asked': ("hook.Add('CalcView','x',function(p,o) return {origin=o} end)\n", set()),
            'handed': ("local function step() a() end\nhook.Add('Think','x',function() if b then return step() end end)\n", set()),
            'reused': ("do local f=function() return 1 end f() end\ndo local g=function() end hook.Add('Think','x',g) end\n", set()),
        }
        with tempfile.TemporaryDirectory(prefix='lua-hook-cases-', dir=REPO / 'out/tmp') as folder:
            paths = []
            for name, (text, _) in cases.items():
                path = Path(folder) / 'lua' / f'{name}.lua'
                path.parent.mkdir(exist_ok=True)
                path.write_text(text, encoding='utf-8')
                paths.append(path)
            found, _, refused = check(paths)
        self.assertEqual(refused, {})
        for name, (_, events) in cases.items():
            with self.subTest(case=name):
                self.assertEqual({hook.split(':')[1] for hook in found if hook.startswith(name + '.lua:')}, events)


if __name__ == '__main__':
    unittest.main()
