"""Checks that every option the RTX package's Remix layers set is one the runtime declares (R2, ADR 0447).

The runtime reads a layer's `key = value` lines into the options it declares and passes over every other key. No
message says that a key is unknown, so an option that a runtime update drops or renames silently stops counting; the
classic install's layer held 15 such keys (R2). This reads the declarations of a runtime source tree (the worktree
runtime/build_runtime.ps1 builds) and lists every key of the packaged layers that none of them names. Reads only;
writes nothing.

Usage: python -I tools/remix_layer_options.py --tree <runtime source tree> [--layers <folder>] [--conf <file>]...
       python -I tools/remix_layer_options.py --tree <runtime source tree> --list
"""
import argparse
import os
import re
import stat
import sys
from pathlib import Path

REPO = Path(__file__).resolve().parents[1]
DEFAULT_LAYERS = REPO / 'packages' / 'runtime' / 'layers'
MARKER = Path('src/dxvk/rtx_render/rtx_option.h')

SUFFIXES = ('.h', '.hpp', '.inl', '.cpp', '.cc')
# A source file with none of these declares no option and names no category or prefix of one: it is not read further.
MARKS = ('RTX_OPTION', 'getOption', 'registerNamespace', 'registerDynamicNamespace', '"rtx.', '"rtx"')

# What can hold the marks of another: a comment (a line comment whose line ends in a backslash goes on), a string (a
# raw one, R"mark(...)mark", first) and a character ('"'; the quotes of 1'000'000 are none). L, u, U and u8 may stand
# before the last two.
TOKEN = re.compile(r'''
    /(?: /(?:[^\\\n]|\\.)* | \*.*?(?:\*/|\Z) )
  | "(?: (?<=R")(?<![0-79A-KM-TV-Za-tv-z_]R")(?P<mark>[^()\\\s]{0,16})\(.*?\)(?P=mark)" | (?:[^"\\\n]|\\.)*" )
  | '(?<![0-9A-KM-TV-Za-tv-z_]')(?:[^'\\\n]|\\.)+'
''', re.S | re.X)
# The preprocessor's branches. Only a literal condition is evaluated; a branch under any other counts as compiled in.
DIRECTIVE = re.compile(r'^[ \t]*#[ \t]*(ifdef|ifndef|if|elifdef|elifndef|elif|else|endif)\b([^\n]*)', re.M)
LITERAL_CONDITION = {'0': False, 'false': False, '1': True, 'true': True}
LITERAL_IF = re.compile(r'^[ \t]*#[ \t]*(?:el)?if\b[ \t(]*(?:0|1|false|true)[ \t)]*$', re.M)

# RTX_OPTION(category, type, name, default, description...) and its variants (rtx_option.h).
OPTION_CALL = re.compile(r'\bRTX_OPTION(?:_FULL|_ENV|_FLAG|_FLAG_ENV|_ARGS)?\s*\(')
# The DXVK and D3D9 settings (`d3d9.*`, `dxvk.*`): config.getOption<T>("name", default).
CONFIG_OPTION = re.compile(r'\bgetOption\s*<[^;()]*?>\s*\(\s*"([^"]+)"')
# Dynamic namespaces (rtx_option_dynamic.cpp): a prefix constant handed to registerNamespace makes every key under
# the prefix an option.
PREFIX_CONSTANT = re.compile(r'\b(k\w*Prefix)\s*=\s*"(rtx\.[^"]*\.)"')
REGISTER_NAMESPACE = re.compile(r'\bregister(?:Dynamic)?Namespace\s*\(\s*(?:\w+::)*(\w+)')
# `name[] = "..."` or `name = "..."`: a category given by a named string constant.
STRING_CONSTANT = re.compile(r'\b(\w+)\s*(?:\[\s*\])?\s*=\s*((?:"(?:[^"\\]|\\.)*"\s*)+);')
DEFINE = re.compile(r'^[ \t]*#[ \t]*define[ \t]+(\w+)\(([^)]*)\)', re.M)
LITERAL = re.compile(r'"((?:[^"\\]|\\.)*)"')
WORD = re.compile(r'\w+')

# The Enhanced sky's settings are declared by the NUMOS library's table, not by RTX_OPTION: at start-up the runtime
# registers each row as rtx.atmosphere.numos.<its key without "rtx.atmosphere.">, a moon row once for each moon, and
# leaves the deprecated rows out (rtx_numos_settings.cpp; settingInfos in the library's settings.cpp). The table is in
# the clone runtime/base.json names. A tree without that clone (an extracted commit) has these keys unchecked.
NUMOS_REGISTRATION = 'src/dxvk/rtx_render/rtx_numos_settings.cpp'
NUMOS_TABLE = 'submodules/numos/include/numos/settings_fields.inl'
NUMOS_HEADER = 'submodules/numos/include/numos/settings.h'
NUMOS_PREFIX, NUMOS_KEY_PREFIX = 'rtx.atmosphere.numos.', 'rtx.atmosphere.'
# NUMOS_SETTING(type, name, default, "key", min, max, flags, "description"); a moon row's key follows moon<N>.
NUMOS_ROW = re.compile(r'\bNUMOS_(MOON_)?SETTING\s*\(')
NUMOS_MOONS = re.compile(r'\bkMaxMoons\s*=\s*(\d+)')
NUMOS_DEPRECATED = re.compile(r'\bNUMOS_SETTING_NO_SAVE\b')


def blank(text: str) -> str:
    """Spaces for everything but the line breaks."""
    return re.sub(r'[^\n]+', lambda run: ' ' * len(run.group()), text)


def live_code(text: str) -> str:
    """`text` with what the compiler does not see blanked: comments, and the branches a literal condition leaves out
    (`#if 0`, the `#else` of `#if 1`), each up to its own #else, #elif or #endif. String literals and line breaks stay,
    so offsets and line numbers hold."""
    code = TOKEN.sub(lambda m: blank(m.group()) if m.group().startswith('/') else m.group(), text)
    if not LITERAL_IF.search(code):
        return code
    pieces, end, dead_from = [], 0, None
    branches = []  # of each open #if: whether this branch is left out, whether an earlier one is certainly taken
    for match in DIRECTIVE.finditer(TOKEN.sub(lambda m: blank(m.group()), code)):  # an '#if' in a raw string is none
        word = match.group(1)
        value = LITERAL_CONDITION.get(match.group(2).strip(' \t()')) if word in ('if', 'elif') else None
        if word.startswith('if'):
            branches.append((value is False, value is True))
        elif not branches:
            continue
        elif word == 'endif':
            branches.pop()
        else:
            taken = branches[-1][1]
            branches[-1] = (taken or value is False, taken or value is True)
        dead = any(left_out for left_out, _ in branches)
        if dead and dead_from is None:
            dead_from = match.end()
        elif not dead and dead_from is not None:
            pieces += [code[end:dead_from], blank(code[dead_from:match.start()])]
            end, dead_from = match.start(), None
    if dead_from is not None:  # left open at the end of the file
        pieces += [code[end:dead_from], blank(code[dead_from:])]
        end = len(code)
    return ''.join(pieces) + code[end:]


def is_link(path: str) -> bool:
    """A symbolic link or a junction."""
    info = os.lstat(path)
    return stat.S_ISLNK(info.st_mode) or bool(getattr(info, 'st_file_attributes', 0) & stat.FILE_ATTRIBUTE_REPARSE_POINT)


def read_text(path) -> str:
    with open(path, encoding='utf-8', errors='replace') as handle:
        return handle.read()


def source_files(tree: Path) -> list:
    """(path below `tree`, live code) of each file under `tree/src` that can hold a declaration. Linked folders are not
    the runtime's source: packman links the USD kits in below src/usd-plugins/_external, 7,772 headers to 1,212."""
    files = []
    for folder, folders, names in os.walk(tree / 'src'):
        folders[:] = sorted(name for name in folders if not is_link(os.path.join(folder, name)))
        for name in sorted(names):
            if os.path.splitext(name)[1] in SUFFIXES:
                text = read_text(os.path.join(folder, name))
                if any(mark in text for mark in MARKS):
                    files.append((Path(folder, name).relative_to(tree).as_posix(), live_code(text)))
    return files


def split_arguments(text: str, start: int, count: int) -> list:
    """The first `count` top-level arguments of the call whose '(' ends just before `start`."""
    args, depth, current, i = [], 0, [], start
    while i < len(text) and len(args) < count:
        c = text[i]
        if c == '"':
            j = i + 1
            while j < len(text) and text[j] != '"':
                j += 2 if text[j] == '\\' else 1
            current.append(text[i:j + 1])
            i = j + 1
            continue
        if c in '([{':
            depth += 1
        elif c in ')]}':
            if depth == 0:
                args.append(''.join(current).strip())
                break
            depth -= 1
        elif c == ',' and depth == 0:
            args.append(''.join(current).strip())
            current = []
            i += 1
            continue
        current.append(c)
        i += 1
    return args


def literal_value(expression: str):
    """The text of adjacent string literals ("a" "b"), or None when the expression holds anything else."""
    if '"' not in expression or LITERAL.sub('', expression).strip():
        return None
    return ''.join(LITERAL.findall(expression))


def on_directive(text: str, offset: int) -> bool:
    """Whether the line of `offset` starts with a '#': a macro's name in its own #define is no use of it."""
    return text[text.rfind('\n', 0, offset) + 1:offset].lstrip().startswith('#')


def place(rel: str, text: str, offset: int) -> str:
    return '%s:%d' % (rel, text.count('\n', 0, offset) + 1)


def enclosing_define(text: str, offset: int):
    """(parameter names, argument lists of the file's invocations) of the #define whose body holds `offset`."""
    for match in reversed(list(DEFINE.finditer(text, 0, offset))):
        end = match.end()
        while True:  # a macro body runs on while its lines end in a backslash
            newline = text.find('\n', end)
            if newline < 0 or newline >= offset or not text[:newline].rstrip().endswith('\\'):
                break
            end = newline + 1
        newline = text.find('\n', end)
        if not (newline < 0 or newline >= offset):
            return None
        name, params = match.group(1), [p.strip() for p in match.group(2).split(',')]
        calls = []
        for call in re.finditer(r'(?<![\w#])' + re.escape(name) + r'\s*\(', text):
            if not on_directive(text, call.start()):
                calls.append(split_arguments(text, call.end(), len(params)))
        return params, calls
    return None


class Declarations:
    def __init__(self):
        self.names = {}       # full option name -> where it is declared
        self.dynamic = {}     # prefix -> where: every key under it is an option
        self.families = {}    # prefix -> (where, why): the names under it cannot be listed from the source
        self.deprecated = {}  # name -> where: a NUMOS setting the table keeps and the runtime does not register
        self.unresolved = []  # (where, category expression) this reader could not read

    def add(self, name: str, where: str):
        self.names.setdefault(name, where)

    def classify(self, key: str):
        """'declared', ('unchecked', prefix) or 'undeclared'."""
        if key in self.names or any(key.startswith(p) for p in self.dynamic):
            return 'declared'
        if key in self.deprecated:
            return 'undeclared'
        family = next((p for p in sorted(self.families, key=len, reverse=True) if key.startswith(p)), None)
        return ('unchecked', family) if family else 'undeclared'


def read_numos_table(tree: Path, found: Declarations):
    """Adds the settings the runtime registers from the NUMOS library's table. Without the table, or with a row this
    cannot read, what is left under their prefix is a family of unchecked names."""
    if not (tree / NUMOS_REGISTRATION).is_file():
        return
    listed = False
    if (tree / NUMOS_TABLE).is_file() and (tree / NUMOS_HEADER).is_file():
        text = live_code(read_text(tree / NUMOS_TABLE))
        moons = NUMOS_MOONS.search(live_code(read_text(tree / NUMOS_HEADER)))
        rows = [row for row in NUMOS_ROW.finditer(text) if not on_directive(text, row.start())]
        listed = bool(rows)
        for row in rows:
            args, where = split_arguments(text, row.end(), 7), place(NUMOS_TABLE, text, row.start())
            key, names = literal_value(args[3]) if len(args) == 7 else None, []
            if key and row.group(1) and moons:
                names = ['moon%d.%s' % (moon, key) for moon in range(int(moons.group(1)))]
            elif key and not row.group(1) and key.startswith(NUMOS_KEY_PREFIX):
                names = [key[len(NUMOS_KEY_PREFIX):]]
            if not names:
                found.unresolved.append((where, row.group().strip('( ') + ', ' + ', '.join(args)))
                listed = False
            for name in names:
                if NUMOS_DEPRECATED.search(args[6]):
                    found.deprecated[NUMOS_PREFIX + name] = where
                else:
                    found.add(NUMOS_PREFIX + name, where)
    if not listed:
        found.families.setdefault(NUMOS_PREFIX, (NUMOS_REGISTRATION, "the NUMOS library's settings table"))


def read_tree(tree: Path) -> Declarations:
    """Every option name the runtime source under `tree/src` declares, and those of its NUMOS clone's table."""
    files = source_files(tree)
    constants, prefixes, registered = {}, {}, set()
    for rel, text in files:
        for match in STRING_CONSTANT.finditer(text):
            constants.setdefault(match.group(1), ''.join(LITERAL.findall(match.group(2))))
        for name, prefix in PREFIX_CONSTANT.findall(text):
            prefixes.setdefault(name, (prefix, rel))
        registered.update(REGISTER_NAMESPACE.findall(text))
    found = Declarations()
    for name in registered & set(prefixes):
        found.dynamic[prefixes[name][0]] = prefixes[name][1]
    for rel, text in files:
        for match in OPTION_CALL.finditer(text):
            if on_directive(text, match.start()):
                continue  # the macro's own #define
            where = place(rel, text, match.start())
            args = split_arguments(text, match.end(), 3)
            if len(args) < 3:
                found.unresolved.append((where, ', '.join(args)))
                continue
            category, name = args[0], args[2]
            simple_name = WORD.fullmatch(name) is not None
            plain = literal_value(category)
            if plain is not None and simple_name:
                found.add('%s.%s' % (plain, name), where)
                continue
            constant = re.fullmatch(r'(?:\w+::)*(\w+)', category)
            if constant and constant.group(1) in constants and simple_name:
                found.add('%s.%s' % (constants[constant.group(1)], name), where)
                continue
            # "prefix" #N inside a #define: one name for each invocation of that macro in the same file.
            stringized = re.fullmatch(r'((?:"(?:[^"\\]|\\.)*"\s*)+)#\s*(\w+)', category)
            if stringized:
                prefix = ''.join(LITERAL.findall(stringized.group(1)))
                macro = enclosing_define(text, match.start())
                if macro and stringized.group(2) in macro[0] and simple_name and macro[1]:
                    index = macro[0].index(stringized.group(2))
                    for call in macro[1]:
                        if index < len(call) and WORD.fullmatch(call[index]):
                            found.add('%s%s.%s' % (prefix, call[index], name), where)
                    continue
                found.families.setdefault(prefix, (where, 'names made by a macro (%s)' % category))
                continue
            found.unresolved.append((where, category))
        for match in CONFIG_OPTION.finditer(text):
            found.add(match.group(1), place(rel, text, match.start()))
    read_numos_table(tree, found)
    return found


def layer_keys(path: Path):
    for number, line in enumerate(path.read_text(encoding='utf-8', errors='replace').splitlines(), 1):
        text = line.strip()
        if text and not text.startswith('#') and '=' in text:
            yield number, text.split('=', 1)[0].strip()


def check(tree: Path, confs: list, out=None) -> int:
    out = out or sys.stdout
    found = read_tree(tree)
    if not found.names:
        print('error: no option declaration found under %s' % (tree / 'src'), file=out)
        return 2
    counts = {'declared': 0, 'undeclared': 0, 'unchecked': 0}
    for conf in confs:
        for number, key in layer_keys(conf):
            kind = found.classify(key)
            if kind == 'declared':
                counts['declared'] += 1
            elif kind == 'undeclared':
                counts['undeclared'] += 1
                where = found.deprecated.get(key)
                why = ' (deprecated in the NUMOS table, not registered: %s)' % where if where else ''
                print('UNDECLARED %s:%d %s%s' % (conf.name, number, key, why), file=out)
            else:
                counts['unchecked'] += 1
                where, why = found.families[kind[1]]
                print('UNCHECKED %s:%d %s (%s: %s)' % (conf.name, number, key, where, why), file=out)
    for where, category in found.unresolved:
        print('NOTE %s: a declaration whose category this check cannot read (%s)' % (where, category), file=out)
    print('%d keys in %d layers: %d declared, %d undeclared, %d unchecked (%d option names read from %s)' % (
        sum(counts.values()), len(confs), counts['declared'], counts['undeclared'], counts['unchecked'],
        len(found.names), tree), file=out)
    return 1 if counts['undeclared'] else 0


def list_options(tree: Path, out=None, notes=None) -> int:
    """The names alone on `out`, one a line, so that lines counted or compared are names; the rest on `notes`."""
    out, notes = out or sys.stdout, notes or sys.stderr
    found = read_tree(tree)
    if not found.names:
        print('error: no option declaration found under %s' % (tree / 'src'), file=notes)
        return 2
    for name in sorted(found.names, key=str.lower):
        print(name, file=out)
    print('%d option names; not among them:' % len(found.names), file=notes)
    for prefix in sorted(found.dynamic):
        print('  %s* (dynamic namespace: every key under it is an option)' % prefix, file=notes)
    for prefix in sorted(found.families):
        print('  %s* (not listed: %s)' % (prefix, found.families[prefix][1]), file=notes)
    return 0


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('--tree', type=Path, required=True, help='the runtime source tree (the patched fork worktree)')
    parser.add_argument('--layers', type=Path, default=DEFAULT_LAYERS,
                        help='folder whose *.conf files are checked (default: packages/runtime/layers)')
    parser.add_argument('--conf', type=Path, action='append', default=[],
                        help='a conf file to check instead of the layers folder (repeatable)')
    parser.add_argument('--list', action='store_true', help='print every option name the tree declares instead')
    args = parser.parse_args(argv)
    if not (args.tree / MARKER).is_file():
        print('error: %s has no %s: not a runtime source tree' % (args.tree, MARKER.as_posix()),
              file=sys.stderr if args.list else sys.stdout)
        return 2
    if args.list:
        return list_options(args.tree)
    confs = args.conf or sorted(args.layers.glob('*.conf'))
    missing = [str(c) for c in confs if not c.is_file()]
    if not confs or missing:
        print('error: no conf file to check' + (': missing ' + ', '.join(missing) if missing else ''))
        return 2
    return check(args.tree, confs)


if __name__ == '__main__':
    sys.exit(main())
