"""A function that also runs while its file loads never puts a new table, string or function into a local of that file.

Garry's Mod's LuaJIT (2.1.0-beta3) compiles a store into an outer local without the collector's barrier while that local's
scope still runs, and keeps using it afterwards (LuaJIT issue 1085). Hot code is counted in 64 shared cells, so one call
while the file loads can be the one that gets compiled. In play the collector then frees what the local still holds, and the
game ends in Lua's core. A field of a table is safe, and so is filling a table in place.

What is stored where is read from LuaJIT's own bytecode, exact for every variable; what runs while a file loads is seen by
running its main chunk among stand-ins, in each realm and twice, with other answers (lua_load_stores_harness.lua)."""
from concurrent.futures import ThreadPoolExecutor
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile
import unittest

REPO = Path(__file__).resolve().parents[2]
HARNESS = Path(__file__).with_name('lua_load_stores_harness.lua')
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'] if p.is_file()), None)
SKIPPED = ('/src/', '/source/', '/tests/', '/licenses/')
# Places that are harmless: '<file under lua/>:<local>', with the reason. The collector's miss matters only where the local is
# the last to hold an object, and where the function stores again after the load.
KNOWN = {
    'autorun/_nativeloader_guard.lua:guardOn': 'active() stores a yes or no',
    'autorun/_nativeloader_guard.lua:library': "adoptDLib stores DLib's own hook table, which DLib holds",
    'autorun/_nativeloader_guard.lua:ulibRegistry': "adoptULib stores ULib's own registry, which ULib holds",
    'entities/seamless_portal/cl_init.lua:mirrored': 'ToggleMirror stores a yes or no',
    'mmdhl/sv_active.lua:N': "load stores the engine's module, which the game's global table holds",
    'remixlua/cl/cl_map_fixes.lua:enabledMaps': 'LoadEnabledMaps runs once, while the file loads, and never again',
    'remixlua/cl/cl_rtx_light_updater.lua:helperModel': 'ReleaseHelpers stores coneModel, which its own local holds',
}
# Files whose main chunk the stand-ins cannot run to its end, with the reason. They are not checked.
NOT_RUN = {}

# ---- Garry's Mod's additions to Lua's syntax, taken out line for line ----
SYNTAX = re.compile(r"""(?P<long>--\[(?P<e1>=*)\[.*?\](?P=e1)\]|\[(?P<e2>=*)\[.*?\](?P=e2)\])|(?P<ccom>/\*.*?\*/)|(?P<com>--[^\n]*)|(?P<slash>//[^\n]*)
|(?P<str>"(?:\\.|[^"\\\n])*"|'(?:\\.|[^'\\\n])*')|(?P<ne>!=)|(?P<and>&&)|(?P<or>\|\|)|(?P<not>!)|(?P<cont>\bcontinue\b)""", re.S | re.X)


def plain(text):
    def sub(m):
        if m['long'] or m['com'] or m['str']:
            return m[0]
        if m['ccom']:
            return '\n' * m[0].count('\n')
        if m['slash']:
            return ''
        return {'ne': '~=', 'and': ' and ', 'or': ' or ', 'not': ' not ', 'cont': 'do break end'}[m.lastgroup]
    return SYNTAX.sub(sub, text.replace('\r\n', '\n'))


# ---- LuaJIT's bytecode dump ----
class Proto:
    parent = None


class Dump:
    """The functions of one file, each with its code, its constants and the outer locals it uses."""

    def __init__(self, data, names):
        self.data, self.at, self.all = data, 4, []
        flags = self.uleb()
        self.skip(0 if flags & 2 else self.uleb())
        stack = []
        while True:
            size = self.uleb()
            if not size:
                break
            stack.append(self.proto(self.at + size, bool(flags & 2), stack, names))
        self.main = stack[-1]

    def byte(self):
        self.at += 1
        return self.data[self.at - 1]

    def skip(self, count):
        self.at += count

    def uleb(self):
        value = shift = 0
        while True:
            c = self.byte()
            value |= (c & 127) << shift
            shift += 7
            if c < 128:
                return value

    def word(self, size):
        self.at += size
        return int.from_bytes(self.data[self.at - size:self.at], 'little')

    def text(self):
        end = self.data.index(0, self.at)
        value, self.at = self.data[self.at:end].decode('utf-8', 'replace'), end + 1
        return value

    def constant(self, stack, owner):
        kind = self.uleb()
        if kind >= 5:
            self.skip(kind - 5)
            return self.data[self.at - kind + 5:self.at].decode('utf-8', 'replace')
        if kind == 0:
            child = stack.pop()
            child.parent = owner
            return child
        if kind == 1:
            items = self.uleb()
            items += 2 * self.uleb()
            for _ in range(items):
                item = self.uleb()
                if item >= 5:
                    self.skip(item - 5)
                for _ in range({3: 1, 4: 2}.get(item, 0)):
                    self.uleb()
        else:
            for _ in range(4 if kind == 4 else 2):
                self.uleb()
        return None

    def proto(self, end, stripped, stack, names):
        q = Proto()
        self.skip(3)
        upvalues, constants, numbers, count, debug, q.line = self.byte(), self.uleb(), self.uleb(), self.uleb(), 0, 0
        if not stripped:
            debug = self.uleb()
            if debug:
                q.line = self.uleb()
                lines = self.uleb()
        q.code = [(names[self.byte()], self.byte(), self.word(2)) for _ in range(count)]
        q.outer = [self.word(2) for _ in range(upvalues)]
        q.constants = [self.constant(stack, q) for _ in range(constants)][::-1]
        q.names = ['?'] * upvalues
        if debug:
            self.at = end - debug + count * (1 if lines < 256 else 2 if lines < 65536 else 4)
            q.names = [self.text() for _ in range(upvalues)]
        self.at = end
        self.all.append(q)
        return q


# How a file is run: its realm, and a second look with every answer the other way round, which may stop early.
RUNS = {'game': [(realm, look) for realm in ('client', 'server') for look in ('first', 'other')], 'menu': [('menu', 'first'), ('menu', 'other')]}
NUMBERS = ('ADD', 'SUB', 'MUL', 'DIV', 'MOD', 'POW', 'LEN', 'UNM', 'NOT', 'KSHORT', 'KNUM', 'KPRI', 'KNIL')
# Calls that answer with a number or a yes or no.
PLAIN = {'RealTime', 'SysTime', 'CurTime', 'UnPredictedCurTime', 'FrameNumber', 'FrameTime', 'tonumber', 'tobool', 'max', 'min', 'floor', 'ceil', 'abs',
         'Clamp', 'Round', 'sqrt', 'GetInt', 'GetFloat', 'GetBool', 'GetNW2Int', 'GetNW2Bool', 'EntIndex', 'Count', 'time', 'IsValid', 'Exists', 'Size', 'Time',
         'isfunction', 'istable', 'isstring', 'isnumber'}


def stores(dump):
    """{first line of a function: the file's own locals it puts a new object into}."""
    found = {}
    for q in dump.all:
        for pc, (op, target, _) in enumerate(q.code):
            if op != 'USETV':
                continue
            owner, index = q, target
            while True:        # the function whose local this is
                link = owner.outer[index]
                owner = owner.parent
                if link & 0x8000:
                    break
                index = link & 0x3fff
            if owner is not dump.main or makes_no_object(q, pc):
                continue
            found.setdefault(q.line, set()).add(q.names[target])
    return found


def makes_no_object(q, pc):
    """Whether the value stored at pc is plainly a number, a yes or no or nil, or a function made here (LuaJIT compiles no making of one)."""
    register = q.code[pc][2]
    for back in range(pc - 1, -1, -1):
        op, a, rest = q.code[back]
        if a != register or op.startswith(('IS', 'J', 'LOOP', 'FOR', 'TSET', 'USET', 'GSET', 'RET', 'UCLO', 'ITER')):
            continue
        if op in ('CALL', 'CALLM'):
            for before in range(back - 1, -1, -1):
                op2, a2, rest2 = q.code[before]
                if a2 == register and op2 in ('GGET', 'TGETS'):
                    return q.constants[rest2 if op2 == 'GGET' else rest2 & 255] in PLAIN
            return False
        return op.startswith(NUMBERS) or op == 'FNEW'
    return False


def lua_files():
    roots = [REPO / 'companion/nativeloader/lua', REPO / 'glass/addon/lua', REPO / 'fluid/addon/lua', REPO / 'fs_accel/addon/lua', REPO / 'vr/addon/lua', REPO / 'packages']
    for root in roots:
        for path in sorted(root.rglob('*.lua')):
            name = path.as_posix()
            if '/lua/' in name and not any(part in name for part in SKIPPED):
                yield path


def check(paths):
    """(violations {'file:local': function's line}, stopped {file: why}) over these files, each in its realms."""
    violations, stopped = {}, {}
    with tempfile.TemporaryDirectory(prefix='lua-load-', dir=scratch()) as folder:
        folder = Path(folder)
        jobs = []
        for i, path in enumerate(paths):
            text = folder / f'{i}.lua'
            text.write_text(plain(path.read_text(encoding='utf-8-sig', errors='replace')), encoding='utf-8', newline='\n')
            jobs.append((path, path.as_posix().split('/lua/', 1)[-1], text))
        (folder / 'list').write_text('\n'.join(str(t).replace('\\', '/') for _, _, t in jobs), encoding='utf-8')
        (folder / 'dump.lua').write_text(
            "io.write(require('jit.vmdef').bcnames,'\\n') for p in io.lines(arg[1]) do local h=io.open(p,'rb') local f,why=loadstring(h:read('*a'),'@x') h:close() "
            "local o=io.open(p..'.out','wb') if f then o:write(string.dump(f)) else o:write('!',why) end o:close() end", encoding='utf-8')
        names = subprocess.run([LUAJIT, folder / 'dump.lua', folder / 'list'], capture_output=True, text=True, check=True).stdout.rstrip('\r\n')
        names = [names[i:i + 6].strip() for i in range(0, len(names), 6)]

        def run(job):
            path, name, text = job
            data = Path(str(text) + '.out').read_bytes()
            if data[:1] != b'\x1b':
                return name, {}, data[1:].decode('utf-8', 'replace'), None
            found, why, ran = stores(Dump(data, names)), None, set()
            # (A file without such a store needs no look at what runs while it loads.)
            for realm, look in RUNS['menu' if '/menu/' in name else 'game'] if found else ():
                result = subprocess.run([LUAJIT, HARNESS, text, realm, look], capture_output=True, encoding='utf-8', errors='replace', timeout=60)
                line = result.stdout.strip() or 'STOPPED ' + result.stderr.strip()
                if look == 'first' and not line.startswith('OK'):
                    why = line.split(' | ')[0]
                ran |= {int(n) for n in re.findall(r'(\d+)x\d+', line.rsplit('|', 1)[-1] if '|' in line else line[2:])}
            return name, found, why, ran
        with ThreadPoolExecutor(8) as pool:
            for name, found, why, ran in pool.map(run, jobs):
                if why:
                    stopped[name] = why
                for line in sorted(set(found) & (ran or set())):
                    for local in found[line]:
                        violations[f'{name}:{local}'] = line
    return violations, stopped


def scratch():
    folder = REPO / 'out/tmp'
    folder.mkdir(parents=True, exist_ok=True)
    return folder


@unittest.skipUnless(LUAJIT, 'LuaJIT is not installed')
class LoadStoresTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.paths = list(lua_files())
        cls.violations, cls.stopped = check(cls.paths)

    def test_no_function_that_runs_while_its_file_loads_replaces_a_local_of_it(self):
        new = {place: line for place, line in self.violations.items() if place not in KNOWN}
        self.assertEqual(new, {}, 'keep the value in a field of a table, or fill the table in place (the numbers are the functions\' lines)')

    def test_every_main_chunk_runs_among_the_stand_ins(self):
        self.assertGreater(len(self.paths), 300)
        self.assertEqual({name: why for name, why in self.stopped.items() if name not in NOT_RUN}, {}, 'teach the harness, or name the file in NOT_RUN')

    def test_the_check_finds_the_fault(self):
        cases = {
            # The Hotloader's list as it was in the crash of 2026-12-23, and what the rule must see besides.
            'published': ('local rows={}\nlocal function publish(t) rows=t end\nfunction mmdhl.Relist() publish({}) end\nmmdhl.Relist()\n', {'rows'}),
            'second': ('local a=1 local b=2\nlocal function f() b={} end f()\n', {'b'}),
            'block': ('if SERVER then\n    local list\n    function mmdhl.Clear() list = {} end\n    mmdhl.Clear()\nend\n', {'list'}),
            'text': ("local key\nlocal function f(x) key=x..'/' end f('a')\n", {'key'}),
            'deep': ('local held\nlocal function f() return function() held={} end end\nf()()\n', {'held'}),
            'syntax': ('local t // of the file\nlocal function f() for i=1,2 do if !t && i!=2 then t={} continue end end end f()\n', {'t'}),
            # Safe: a field, a table filled in place, numbers, nil, a function that only runs later, a local of a function that has ended.
            'field': ('local s={}\nlocal function f() s.rows={} s[1]={} end f()\n', set()),
            'filled': ('local t={}\nlocal function f() for k in pairs(t) do t[k]=nil end end f()\n', set()),
            'numbers': ("local n,at,on,none=0,0,false,{}\nlocal function f() n=n+1 at=RealTime()+5 on=#{}>0 none=nil n=math.max(1,2) end f()\n", set()),
            'later': ("local t\nhook.Add('Think','x',function() t={} end)\ntimer.Simple(0,function() t={} end)\n", set()),
            'ended': ('local function make() local cache return function() cache=cache or {} return cache end end\nlocal get=make() get()\n', set()),
        }
        with tempfile.TemporaryDirectory(prefix='lua-load-cases-', dir=scratch()) as folder:
            paths = []
            for name, (text, _) in cases.items():
                path = Path(folder) / 'lua' / f'{name}.lua'
                path.parent.mkdir(exist_ok=True)
                path.write_text(text, encoding='utf-8')
                paths.append(path)
            violations, stopped = check(paths)
        self.assertEqual(stopped, {})
        for name, (_, locals_) in cases.items():
            with self.subTest(case=name):
                self.assertEqual({place.split(':')[1] for place in violations if place.startswith(name + '.lua:')}, locals_)


if __name__ == '__main__':
    unittest.main()
