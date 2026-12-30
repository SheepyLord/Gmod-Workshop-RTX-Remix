"""What the RTX package's Lua files do, read from LuaJIT's bytecode: for tests that look for a mistake on every path of a file.

A regular expression over the source guesses at names; the bytecode says which variable, which function and which value is
meant. Nothing of a file is run. A File holds the file's functions; follow() walks one function and says what each register
held at a call, a store or a return. Calls are resolved exactly for local functions and by name for fields and methods."""
import os
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

REPO = Path(__file__).resolve().parents[2]
LUAJIT = shutil.which('luajit') or next((str(p) for p in [
    Path(os.environ.get('LOCALAPPDATA', '')) / 'Programs/LuaJIT/bin/luajit.exe'] if p.is_file()), None)
ROOTS = ('companion/nativeloader/lua', 'glass/addon/lua', 'fluid/addon/lua', 'fs_accel/addon/lua', 'vr/addon/lua', 'packages')
SKIPPED = ('/src/', '/source/', '/tests/', '/licenses/')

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
class Function:
    """One function: code is a list of (operation, a, b, c, d); entry n of constants is operand n."""
    parent = None

    def local(self, register, at):
        """The local that lives in this register at entry `at` of the code, or None for a passing value."""
        at += 1     # the dump leaves out the header, which LuaJIT counts as entry 0
        for name, begin, end in self.locals:
            if begin > at:
                break
            if at < end:
                if register == 0:
                    return name
                register -= 1
        return None


class File:
    """All functions of a file; main is its own chunk."""

    def __init__(self, data, names):
        self.data, self.at, self.functions = data, 4, []
        flags = self._uleb()
        if not flags & 2:
            name = self._uleb()
            self.at += name
        stack = []
        while size := self._uleb():
            stack.append(self._function(self.at + size, stack, names))
        self.main = stack[-1]

    def owner(self, function, index):
        """The function whose local an upvalue is, and the local's register there."""
        while True:
            link, function = function.outer[index], function.parent
            if link & 0x8000:
                return function, link & 0xff
            index = link & 0x3fff

    def _byte(self):
        self.at += 1
        return self.data[self.at - 1]

    def _word(self, size):
        self.at += size
        return int.from_bytes(self.data[self.at - size:self.at], 'little')

    def _uleb(self):
        value = shift = 0
        while True:
            c = self._byte()
            value |= (c & 127) << shift
            shift += 7
            if c < 128:
                return value

    def _text(self):
        end = self.data.index(0, self.at)
        value, self.at = self.data[self.at:end].decode('utf-8', 'replace'), end + 1
        return value

    def _constant(self, stack, owner):
        kind = self._uleb()
        if kind >= 5:
            self.at += kind - 5
            return self.data[self.at - kind + 5:self.at].decode('utf-8', 'replace')
        if kind == 0:
            child = stack.pop()
            child.parent = owner
            return child
        if kind == 1:
            items = self._uleb()
            items += 2 * self._uleb()
            for _ in range(items):
                item = self._uleb()
                if item >= 5:
                    self.at += item - 5
                for _ in range({3: 1, 4: 2}.get(item, 0)):
                    self._uleb()
        else:
            for _ in range(4 if kind == 4 else 2):
                self._uleb()
        return None

    def _function(self, end, stack, names):
        f = Function()
        self.at += 3        # flags, parameters, frame size
        upvalues, constants, _, count = self._byte(), self._uleb(), self._uleb(), self._uleb()
        debug, f.line, lines = self._uleb(), 0, 0
        if debug:
            f.line, lines = self._uleb(), self._uleb()
        words = [self._word(4) for _ in range(count)]
        f.code = [(names[w & 255], w >> 8 & 255, w >> 24, w >> 16 & 255, w >> 16) for w in words]
        f.outer = [self._word(2) for _ in range(upvalues)]
        f.constants = [self._constant(stack, f) for _ in range(constants)][::-1]
        f.lines, f.names, f.locals = [f.line] * count, ['?'] * upvalues, []
        if debug:
            self.at = end - debug
            width = 1 if lines < 256 else 2 if lines < 65536 else 4
            f.lines = [f.line + self._word(width) for _ in range(count)]
            f.names = [self._text() for _ in range(upvalues)]
            begin = 0
            while kind := self.data[self.at]:
                if kind < 7:
                    self.at += 1
                name = f'({kind})' if kind < 7 else self._text()
                begin += self._uleb()
                f.locals.append((name, begin, begin + self._uleb()))
        self.at = end
        self.functions.append(f)
        return f


# ---- What the registers hold ----
# A value is ('function', Function), ('variable', key), ('field', table or None, name), ('global', name), ('text', string),
# ('nil',), or None for anything else. A variable's key names its function, its register and its name: registers are used again.
QUIET = ('IS', 'J', 'LOOP', 'FOR', 'ITER', 'TSET', 'USET', 'GSET', 'RET', 'UCLO')


def variable(function, register, name):
    return id(function), register, name


def follow(file, function):
    """For each entry of a function's code: its number, the entry and what the registers hold before it."""
    held = {}
    for at, entry in enumerate(function.code):
        yield at, entry, held
        op, a, b, c, d = entry
        if op == 'FNEW':
            held[a] = ('function', function.constants[d])
        elif op == 'MOV':
            name = function.local(d, at)
            held[a] = held.get(d) if name is None else ('variable', variable(function, d, name))
        elif op == 'UGET':
            held[a] = ('variable', variable(*file.owner(function, d), function.names[d]))
        elif op == 'GGET':
            held[a] = ('global', function.constants[d])
        elif op == 'TGETS':
            name = function.local(b, at)
            held[a] = ('field', held.get(b) if name is None else ('variable', variable(function, b, name)), function.constants[c])
        elif op == 'KSTR':
            held[a] = ('text', function.constants[d])
        elif op == 'KPRI':
            held[a] = ('nil',) if d == 0 else None
        elif op.startswith('CALL'):
            for register in [r for r in held if r >= a]:
                del held[register]
        elif not op.startswith(QUIET):
            held.pop(a, None)


def arguments(entry, held, shift):
    """What a call's argument registers hold, in order."""
    op, a, _, c, d = entry
    count = d - 1 if op == 'CALLT' else d if op == 'CALLMT' else c if op == 'CALLM' else c - 1
    return [held.get(register) for register in range(a + 1 + shift, a + 1 + shift + max(0, count))]


class Functions:
    """Which functions a value can be: each local function by its variable, and by name what is put into a field or a global."""

    def __init__(self, file):
        self.file, self.variables, self.fields, self.globals = file, {}, {}, {}
        later = []
        for f in file.functions:
            for at, (op, a, b, c, d), held in follow(file, f):
                if op in ('FNEW', 'MOV') and (name := f.local(a, at + 1)) is not None:
                    value = ('function', f.constants[d]) if op == 'FNEW' else held.get(d)
                    self._bind(self.variables, variable(f, a, name), value)
                elif op == 'USETV':
                    self._bind(self.variables, variable(*file.owner(f, a), f.names[a]), held.get(d))
                elif op in ('TSETS', 'GSET'):
                    name = f.local(a, at)
                    value = held.get(a) if name is None else ('variable', variable(f, a, name))
                    later.append((self.fields if op == 'TSETS' else self.globals, f.constants[c if op == 'TSETS' else d], value))
        for table, name, value in later:        # (one field put into another adds nothing: fields are told apart by name alone)
            if value and value[0] in ('function', 'variable'):
                table.setdefault(name, []).extend(self.of(value) or ())

    @staticmethod
    def _bind(table, key, value):
        if value and value[0] == 'function':
            table.setdefault(key, []).append(value[1])

    def of(self, value):
        """The functions a value can be, or None when nothing is known about it."""
        if not value:
            return None
        if value[0] == 'function':
            return [value[1]]
        table = {'variable': self.variables, 'field': self.fields, 'global': self.globals}.get(value[0])
        return table.get(value[-1]) if table is not None else None


# ---- The package's files ----
def lua_files():
    for root in ROOTS:
        for path in sorted((REPO / root).rglob('*.lua')):
            name = path.as_posix()
            if '/lua/' in name and not any(part in name for part in SKIPPED):
                yield path


def short(path):
    """A file's path under lua/, as Garry's Mod names it."""
    return Path(path).as_posix().split('/lua/', 1)[-1]


def read(paths):
    """({path: File}, {path: why LuaJIT refused it}, 1 where a call's arguments start one register later, else 0)."""
    files, refused = {}, {}
    scratch = REPO / 'out/tmp'
    scratch.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix='lua-bytecode-', dir=scratch) as folder:
        folder, texts = Path(folder), []
        for i, path in enumerate(paths):
            text = folder / f'{i}.lua'
            text.write_text(plain(Path(path).read_text(encoding='utf-8-sig', errors='replace')), encoding='utf-8', newline='\n')
            texts.append(text)
        (folder / 'list').write_text('\n'.join(t.as_posix() for t in texts), encoding='utf-8')
        (folder / 'dump.lua').write_text(
            "io.write(require('ffi').abi('gc64') and 1 or 0,require('jit.vmdef').bcnames) for p in io.lines(arg[1]) do local h=io.open(p,'rb') "
            "local f,why=loadstring(h:read('*a'),'@x') h:close() local o=io.open(p..'.out','wb') if f then o:write(string.dump(f)) else o:write('!',why) end o:close() end",
            encoding='utf-8')
        answer = subprocess.run([LUAJIT, folder / 'dump.lua', folder / 'list'], capture_output=True, text=True, check=True).stdout
        names = [answer[i:i + 6].strip() for i in range(1, len(answer), 6)]
        for path, text in zip(paths, texts):
            data = Path(str(text) + '.out').read_bytes()
            if data[:1] == b'\x1b':
                files[path] = File(data, names)
            else:
                refused[path] = data[1:].decode('utf-8', 'replace')
    return files, refused, int(answer[:1])
