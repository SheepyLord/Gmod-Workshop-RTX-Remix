"""A function that runs while the owner of an outer local still runs, and again later, puts no new table or text into that local.

Garry's Mod's LuaJIT compiles such a store without telling the garbage collector (LuaJIT issue 1085); after the owner has
ended the collector can free what the local still holds. test_lua_load_stores.py runs each file's main chunk among stand-ins
and so sees the locals of files. This test only reads the bytecode (lua_bytecode.py) and follows the calls, so it also sees
the locals of functions, mostly of windows being built, and calls at load that need a certain setting."""
from pathlib import Path
import tempfile
import unittest

from lua_bytecode import LUAJIT, QUIET, REPO, Functions, arguments, follow, lua_files, read, short, variable

WINDOW = 'the window that owns it: rare, only while it is open; put it into a field when the window is next changed'
# Places left as they are: '<file under lua/>:<local>', with the reason.
KNOWN = {
    'advanced_bodygroup_tool/cl_vertex_keep_editor.lua:cutRows': WINDOW,
    'advmat/cl_60_texpicker.lua:activeDir': WINDOW,
    'advmat/cl_80_browser.lua:selectedRule': WINDOW,
    'autorun/_nativeloader_guard.lua:guardOn': 'a yes or no',
    'autorun/_nativeloader_guard.lua:library': "DLib's own hook table, which DLib holds",
    'autorun/_nativeloader_guard.lua:ulibRegistry': "ULib's own registry, which ULib holds",
    'autorun/client/nativeloader_menu.lua:last_value': 'a number',
    'bullet_break_simulator/cl_40_damage.lua:vertices': 'the inner function never runs after the outer one has ended',
    'mmd_vmd_npc/cl_importer.lua:shownFlexes': WINDOW,
    'mmd_vmd_npc/cl_importer.lua:shownVersion': 'a number',
    'mmd_vmd_npc/cl_menu.lua:lastPopulateSignature': WINDOW,
    'mmd_vmd_npc/cl_music.lua:chosen': WINDOW,
    'mmd_vmd_npc/cl_music.lua:signature': WINDOW,
    'entities/seamless_portal/cl_init.lua:mirrored': 'a yes or no',
    'mmdhl/active.lua:N': "the engine's module, which the game's global table holds",
    'mmdhl/carrier.lua:pos': 'a number',
    'mmdhl/first_person.lua:pending': 'a number',
    'mmdhl/separator/editor.lua:rows': WINDOW,
    'nativeloader/enhanced_editor_panel.lua:last': WINDOW,
    'nativeloader/enhanced_editor_panel.lua:lastState': 'one of a few texts the file itself holds',
    'nativeloader/enhanced_editor_panel.lua:revision': 'a number',
    'nativeloader/enhanced_editor_panel.lua:shown': WINDOW,
    'nativeloader/menu/loader_update.lua:mode': 'one of a few texts the file itself holds',
    'nativeloader/menu/requirements.lua:badgeMenu': "GMod's own menu panel, which the game holds",
    'remixlua/cl/cl_rtx_light_updater.lua:helperModel': 'coneModel, which its own local holds',
    'remixlua/cl/cl_rtx_topbr_conversion.lua:family': WINDOW,
    'remixlua/cl/cl_rtx_topbr_conversion.lua:rowUpdates': WINDOW,
    'remixlua/cl/cl_rtx_topbr_conversion.lua:rows': WINDOW,
    'remixlua/cl/cl_rtx_topbr_conversion.lua:selected': WINDOW,
    'remixlua/cl/cl_rtx_topbr_conversion.lua:signature': WINDOW,
    'remixlua/cl/cl_rtx_topbr_conversion.lua:targetsKey': WINDOW,
    'weapons/gmod_tool/stools/mmd_vmd_npc.lua:importState': WINDOW,
}
# The game's own libraries: a call of hook.Add is no call of a function of the file that is named Add as well.
GAME = set('''ai baseclass bit concommand cookie coroutine cvars debug derma draw drive duplicator effects engine ents file game gamemode gmod gui halo hook http
input jit killicon language list markup math matproxy menubar mesh net notification numpad os package physenv player presets properties render resource saverestore
scripted_ents search sound spawnmenu sql steamworks string surface system table team timer umsg undo usermessage utf8 util vgui weapons widgets'''.split())
# What calls a function handed to it before it comes back.
AT_ONCE = {'pcall', 'xpcall', 'ProtectedCall', 'sort', 'ForEach', 'foreach', 'gsub'}
NUMBERS = ('ADD', 'SUB', 'MUL', 'DIV', 'MOD', 'POW', 'LEN', 'UNM', 'NOT', 'KSHORT', 'KNUM', 'KPRI', 'KNIL', 'FNEW')     # (nor does LuaJIT compile the making of a function)
PLAIN = {'RealTime', 'SysTime', 'CurTime', 'UnPredictedCurTime', 'FrameNumber', 'FrameTime', 'tonumber', 'tobool', 'max', 'min', 'floor', 'ceil', 'abs', 'Clamp',
         'Round', 'sqrt', 'GetInt', 'GetFloat', 'GetBool', 'GetNW2Int', 'GetNW2Bool', 'EntIndex', 'Count', 'IsValid', 'Exists', 'Size', 'Time', 'isfunction', 'istable',
         'isstring', 'isnumber', 'Distance', 'GetValue'}


def a_number(function, at):
    """Whether the value stored at entry `at` is plainly a number, a yes or no or nil, or a function made here."""
    register = function.code[at][4]
    for back in range(at - 1, -1, -1):
        op, a, *_ = function.code[back]
        if a != register or op.startswith(QUIET):
            continue
        if op in ('CALL', 'CALLM'):
            for before in range(back - 1, -1, -1):
                op2, a2, _, c2, d2 = function.code[before]
                if a2 == register and op2 in ('GGET', 'TGETS', 'UGET', 'MOV'):
                    return {'GGET': lambda: function.constants[d2], 'TGETS': lambda: function.constants[c2], 'UGET': lambda: function.names[d2],
                            'MOV': lambda: function.local(d2, before)}[op2]() in PLAIN
            return False
        return op.startswith(NUMBERS)
    return False


def places(file, shift):
    """{local: lines where a function that lives on puts something new into it, though it can also run while the local's owner still runs}."""
    known, calls, made, alive = Functions(file), {}, {}, set()

    def lives(value):
        for function in known.of(value) or ():
            alive.add(id(function))
    for f in file.functions:
        mine = calls[id(f)] = []
        for at, entry, held in follow(file, f):
            op, a, b, c, d = entry
            if op == 'FNEW':
                made[id(f.constants[d])] = id(f), at
            elif op.startswith('CALL'):
                called, given = held.get(a), arguments(entry, held, shift)
                mine.append((at, called))
                if called and called[-1] in AT_ONCE:
                    mine += [(at, value) for value in given]
                else:
                    for value in given:
                        lives(value)
            elif op.startswith(('TSET', 'GSET')):
                name = f.local(a, at)
                lives(held.get(a) if name is None else ('variable', variable(f, a, name)))
            elif op in ('RET1', 'RET', 'RETM'):
                for register in range(a, a + max(1, d)):
                    lives(held.get(register))
    # A function that one of them uses lives as long.
    while True:
        more = {id(g) for f in file.functions if id(f) in alive for i in range(len(f.outer))
                for g in known.variables.get(variable(*file.owner(f, i), f.names[i]), ())} - alive
        if not more:
            break
        alive |= more

    def targets(value):
        if value and value[0] == 'field' and value[1] and value[1][0] == 'global' and value[1][1] in GAME:
            return ()
        return known.of(value) or ()
    found = {}
    for owner in file.functions:
        # What each call of the owner's own body leads to: not to a function the owner makes only later (a file that first ends
        # what it left behind before a Lua refresh calls the functions of then, not its own of the same name).
        reached = {}
        for at, value in calls[id(owner)]:
            todo, seen = list(targets(value)), set()
            while todo:
                f = todo.pop()
                by, when = made.get(id(f), (0, 0))
                if id(f) not in seen and not (by == id(owner) and when > at):
                    seen.add(id(f))
                    reached[id(f)] = f
                    todo += [g for _, inner in calls[id(f)] for g in targets(inner)]
        for f in reached.values():
            if f is owner or id(f) not in alive:
                continue
            for at, (op, a, *_) in enumerate(f.code):
                if op == 'USETV' and file.owner(f, a)[0] is owner and not a_number(f, at):
                    found.setdefault(f.names[a], set()).add(f.lines[at])
    return found


def check(paths):
    files, refused, shift = read(paths)
    found = {f'{short(path)}:{name}': lines for path, file in files.items() for name, lines in places(file, shift).items()}
    return found, {short(path): why for path, why in refused.items()}


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class OpenLocalsTests(unittest.TestCase):
    maxDiff = None

    @classmethod
    def setUpClass(cls):
        cls.paths = list(lua_files())
        cls.found, cls.refused = check(cls.paths)

    def test_no_new_place(self):
        new = {place: sorted(lines) for place, lines in self.found.items() if place not in KNOWN}
        self.assertEqual(new, {}, 'keep the value in a field of a table, or fill the table in place (the numbers are the storing lines)')

    def test_every_file_is_read(self):
        self.assertEqual(self.refused, {})
        self.assertGreater(len(self.paths), 300)

    def test_the_known_ones_are_still_there(self):
        self.assertEqual([place for place in KNOWN if place not in self.found], [], 'take it out of KNOWN')

    def test_the_check_finds_the_fault(self):
        cases = {
            # A window that keeps what it shows, and the Hotloader's list as it was in the crash of 2026-12-23.
            'window': ("function Open(list)\n local rows={}\n local function fill() rows={} end\n fill()\n list.OnChange=fill\nend\n", {'rows'}),
            'published': ('local rows={}\nlocal function publish(t) rows=t end\nfunction M.Relist() publish({}) end\nM.Relist()\n', {'rows'}),
            'setting': ("local script\nlocal function install() script='a'..language() end\nif wanted() then install() timer.Create('x',2,0,install) end\n", {'script'}),
            'protected': ("local index\nlocal function sweep() index={} end\npcall(sweep)\nhook.Add('Think','x',sweep)\n", {'index'}),
            # Safe: only later, only once, numbers, a field, filled in place, a game function of the same name.
            'later': ("function Open(p)\n local rows\n p.Think=function() rows={} end\nend\n", set()),
            'once': ('local all={}\nlocal function load() all=read() end\nload()\n', set()),
            'numbers': ("function Open(p)\n local at=0\n local function f() at=RealTime()+1 end f() p.Think=f\nend\n", set()),
            'field': ("function Open(p)\n local s={}\n local function f() s.rows={} end f() p.Think=f\nend\n", set()),
            'filled': ("local t={}\nlocal function f() for k in pairs(t) do t[k]=nil end t[1]={} end f() hook.Add('Think','x',f)\n", set()),
            'refreshed': ("local held\nif M.Stop then M.Stop() end\nfunction M.Stop() held={} end\nhook.Add('ShutDown','x',M.Stop)\n", set()),
            'names': ("local list\nfunction M.Add() list={} end\nhook.Add('Think','x',function() end)\n", set()),
        }
        with tempfile.TemporaryDirectory(prefix='lua-open-cases-', dir=REPO / 'out/tmp') as folder:
            paths = []
            for name, (text, _) in cases.items():
                path = Path(folder) / 'lua' / f'{name}.lua'
                path.parent.mkdir(exist_ok=True)
                path.write_text(text, encoding='utf-8')
                paths.append(path)
            found, refused = check(paths)
        self.assertEqual(refused, {})
        for name, (_, locals_) in cases.items():
            with self.subTest(case=name):
                self.assertEqual({place.split(':')[1] for place in found if place.startswith(name + '.lua:')}, locals_)


if __name__ == '__main__':
    unittest.main()
