"""Where the RTX fixes' byte signatures land in a game build, and whether a detour placed there starts at a function's
entry (ADR 0291: one signature matched five bytes into its function for a year and a half).

  python tools/qa/hook_signature_audit.py --source <patched fixes source folder> --game <game root> [--json]

Reads the x64 signatures and the modules they are scanned in from the C++ sources, finds each in the game's
bin/win64 DLLs, and compares the first match (the one the module uses) with the DLL's exception table. Read-only.
Exit codes: 0 no detour starts inside a function (one whose signature matches nothing is only noted); 1 a detour's
signature matches inside a function; 2 bad arguments."""
import argparse
import json
import re
import struct
import sys
from pathlib import Path

TOKENS = re.compile(r'(?:[0-9A-Fa-f]{2}|\?{1,2})(?: +(?:[0-9A-Fa-f]{2}|\?{1,2}))*')
# static const char X[] = "..."; and a header's inline constexpr char X[] = "...";
ARRAY = re.compile(r'(?:static\s+|inline\s+)?(?:const|constexpr)\s+char\s+(\w+)\s*\[\s*\]\s*=\s*((?:"[^"\n]*"\s*)+);')
# constexpr auto& X = Namespace::Y;  (another name for an array)
ALIAS = re.compile(r'(?:const|constexpr)\s+auto\s*&\s*(\w+)\s*=\s*(?:\w+::)*(\w+)\s*;')
# ScanSign(module, NAME, length) and ScanFunctionEntry(module, NAME, "label"[, ...]): both find a signature's first match.
SCAN = re.compile(r'(?:(\w+)\s*=\s*(?:\w+\s*<[^<>]*>\s*\(\s*|\(\s*[\w:\s\*]+\)\s*)*)?'
                  r'(ScanSign|ScanFunctionEntry)\(\s*(\w+)\s*,\s*(?:\w+::)*(\w+)\s*,')
MODULE = re.compile(r'(\w+)\s*=\s*GetModuleHandle\w*\(\s*"([^"]+)"')
HOOK = re.compile(r'Setup_Hook\(\s*\w+\s*,\s*(\w+)\s*\)')
CONDITION = re.compile(r'#\s*(ifdef|ifndef|if|elif|else|endif)\b\s*(.*)')
EXECUTABLE = 0x20000000


def without_comments(text: str) -> str:
    """The source without // and /* */ comments; string literals are kept as they are."""
    out, index, length = [], 0, len(text)
    while index < length:
        char = text[index]
        if char == '"':
            end = index + 1
            while end < length and text[end] != '"' and text[end] != '\n':
                end += 2 if text[end] == '\\' else 1
            out.append(text[index:end + 1])
            index = end + 1
        elif text.startswith('//', index):
            end = text.find('\n', index)
            index = length if end < 0 else end
        elif text.startswith('/*', index):
            end = text.find('*/', index + 2)
            out.append('\n' * text.count('\n', index, length if end < 0 else end))
            index = length if end < 0 else end + 2
        else:
            out.append(char)
            index += 1
    return ''.join(out)


def x64_text(text: str) -> str:
    """The source as an x64 build sees it, as far as _WIN64 and WIN64 decide: other lines are blanked."""
    out, stack = [], []  # stack: [decided by WIN64, active in x64]
    for line in without_comments(text).splitlines():
        match = CONDITION.match(line.strip())
        if match:
            kind, rest = match[1], match[2].split('//')[0].strip()
            if kind in ('ifdef', 'ifndef', 'if'):
                win64 = kind != 'if' and rest in ('_WIN64', 'WIN64')
                stack.append([win64, (kind == 'ifdef') if win64 else True])
            elif kind in ('else', 'elif') and stack:
                if stack[-1][0]:
                    stack[-1][1] = not stack[-1][1] if kind == 'else' else True
            elif kind == 'endif' and stack:
                stack.pop()
            out.append('')
            continue
        out.append(line if all(active for _, active in stack) else '')
    return '\n'.join(out)


def signature_arrays(text: str) -> dict[str, str]:
    """NAME -> signature for every array of hex bytes and wildcards in the text."""
    arrays = {}
    for match in ARRAY.finditer(text):
        value = ''.join(re.findall(r'"([^"\n]*)"', match[2])).strip()
        if TOKENS.fullmatch(value) and len(value.split()) >= 3:
            arrays[match[1]] = ' '.join(value.split())
    return arrays


def source_signatures(folder: Path) -> list[dict]:
    """Every signature array of the sources with the module it is scanned in and whether its match takes a detour."""
    found = []
    shared = {}  # arrays a header defines for the files that include it
    for path in sorted(folder.rglob('*.h')) + sorted(folder.rglob('*.hpp')):
        shared.update(signature_arrays(x64_text(path.read_text(encoding='utf-8', errors='replace'))))
    for path in sorted(folder.rglob('*.cpp')):
        text = x64_text(path.read_text(encoding='utf-8', errors='replace'))
        own = signature_arrays(text)
        arrays = dict(shared, **own)
        for alias, target in ALIAS.findall(text):
            if target in arrays:
                arrays[alias] = arrays[target]
                own[alias] = arrays[target]
        if not arrays:
            continue
        modules = {}
        for variable, name in MODULE.findall(text):
            modules.setdefault(variable, []).append(name)  # a fallback name follows the first one
        hooked = set(HOOK.findall(text))
        used = {}
        for variable, scanner, module, name in SCAN.findall(text):
            if name in arrays:
                # ScanFunctionEntry refuses a match inside a function itself (the fixes' nineteenth patch).
                use = (tuple(modules.get(module, ())), bool(variable) and variable in hooked, scanner == 'ScanFunctionEntry')
                if use not in used.setdefault(name, []):
                    used[name].append(use)
        for name, signature in arrays.items():
            if name not in used and name not in own:
                continue  # a header's array this file does not scan for
            for names, hook, checked in used.get(name) or [((), False, False)]:
                found.append({'file': path.relative_to(folder).as_posix(), 'name': name, 'signature': signature,
                              'modules': list(names), 'hook': hook, 'checked': checked})
    return found


class Image:
    """A 64-bit PE file's executable sections and the begin addresses of its exception table."""

    def __init__(self, path: Path):
        self.data = data = path.read_bytes()
        header = struct.unpack_from('<I', data, 0x3c)[0]
        if data[:2] != b'MZ' or data[header:header + 4] != b'PE\0\0':
            raise ValueError(f'{path.name} is not a PE image')
        optional = header + 24
        if struct.unpack_from('<H', data, optional)[0] != 0x20b:
            raise ValueError(f'{path.name} is not a 64-bit image')
        count = struct.unpack_from('<H', data, header + 6)[0]
        table = optional + struct.unpack_from('<H', data, header + 20)[0]
        self.sections = []
        for index in range(count):
            _, virtual, rva, raw, offset = struct.unpack_from('<8sIIII', data, table + index * 40)
            self.sections.append((rva, max(virtual, raw), raw, offset, struct.unpack_from('<I', data, table + index * 40 + 36)[0]))
        rva, size = struct.unpack_from('<II', data, optional + 112 + 3 * 8)
        start = self.offset(rva) if size else None
        self.functions = sorted(struct.unpack_from('<II', data, start + index * 12) for index in range(size // 12)) if start else []
        self.begins = {begin for begin, _ in self.functions}

    def offset(self, rva: int):
        for base, span, raw, offset, _ in self.sections:
            if base <= rva < base + span and rva - base < raw:
                return offset + rva - base
        return None

    def matches(self, signature: str) -> list[int]:
        pattern = b''.join(b'.' if token.startswith('?') else re.escape(bytes([int(token, 16)])) for token in signature.split())
        found = []
        for base, _, raw, offset, flags in self.sections:
            if flags & EXECUTABLE:
                found += [base + match.start() for match in re.finditer(pattern, self.data[offset:offset + raw], re.S)]
        return sorted(found)

    def place(self, rva: int) -> tuple[str, int | None]:
        """('entry', None), ('inside', bytes after the function's begin) or ('unlisted', None): no unwind data there."""
        if rva in self.begins:
            return 'entry', None
        for begin, end in self.functions:
            if begin < rva < end:
                return 'inside', rva - begin
        return 'unlisted', None


def audit(source: Path, game_bin: Path) -> list[dict]:
    images = {}

    def image(name):
        key = name.lower()
        if key not in images:
            path = game_bin / name
            images[key] = Image(path) if path.is_file() else None
        return images[key]

    signatures = source_signatures(source)
    named = sorted({name for s in signatures for name in s['modules']})
    rows = []
    for entry in signatures:
        # The module is the first of the names the source gives that this game has (a fallback name may follow);
        # a signature whose scan names no module here is looked for in every module the sources name.
        known = [name for name in entry['modules'] if image(name) is not None][:1] or entry['modules'][:1]
        row = dict(entry, results=[])
        for module in known or named:
            loaded = image(module)
            if loaded is None:
                if known:
                    row['results'].append({'module': module, 'missing': True})
                continue
            found = loaded.matches(entry['signature'])
            if not found and not known:
                continue
            result = {'module': module, 'matches': len(found)}
            if found:
                kind, after = loaded.place(found[0])
                result.update(rva=found[0], place=kind, bytes_after_entry=after, aligned=found[0] % 16 == 0)
            row['results'].append(result)
        rows.append(row)
    return rows


def findings(rows: list[dict]) -> tuple[list[str], list[str]]:
    """(problems, notes). A detour placed inside a function is a problem. A signature that matches nothing, a module
    the game lacks, and a match the module's own entry check refuses are notes: that scan gives the module nothing."""
    problems, notes = [], []
    for row in rows:
        if not row['hook'] and not row['checked']:
            continue
        for result in row['results']:
            where = f"{row['name']} ({row['file']}) in {result['module']}"
            if result.get('missing'):
                notes.append(f'{where}: this game has no such module')
            elif not result['matches']:
                notes.append(f'{where}: no match in this game build')
            elif result['place'] == 'inside':
                text = f"matches {result['bytes_after_entry']} bytes inside a function (rva {result['rva']:#x})"
                if row['checked']:
                    notes.append(f'{where}: {text}; the module refuses such a match')
                else:
                    problems.append(f'{where}: {text}')
    return problems, notes


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('--source', type=Path, required=True, help="the patched fixes' source folder (a build's <Work>\\fixes\\source)")
    parser.add_argument('--game', type=Path, required=True, help='a Garry\'s Mod root; its bin\\win64 is read')
    parser.add_argument('--json', action='store_true')
    args = parser.parse_args(argv)
    game_bin = args.game / 'bin' / 'win64'
    if not args.source.is_dir() or not game_bin.is_dir():
        print('hook_signature_audit: --source must be a folder and --game a game root with bin\\win64', file=sys.stderr)
        return 2
    rows = audit(args.source, game_bin)
    problems, notes = findings(rows)
    if args.json:
        print(json.dumps({'signatures': rows, 'problems': problems, 'notes': notes}, indent=1))
    else:
        for row in rows:
            kind = ('detour' if row['hook'] else 'scan  ') + ('*' if row['checked'] else ' ')
            if not row['results']:
                print(f"{kind} {row['name']:38s} {'-':22s} matches in no module the sources name")
            for result in row['results']:
                if result.get('missing'):
                    text = 'module not in this game'
                elif not result['matches']:
                    text = 'no match'
                else:
                    place = {'entry': "a function's entry", 'unlisted': 'no unwind data there (a leaf, or not a function)'}.get(
                        result['place'], f"INSIDE a function, {result['bytes_after_entry']} bytes after its entry")
                    text = (f"{result['matches']} match(es), first at rva {result['rva']:#x}: {place}"
                            + ('' if result['aligned'] else ', not 16-byte aligned'))
                print(f"{kind} {row['name']:38s} {result['module']:22s} {text}")
        print(f'{len(rows)} signature uses (* the module checks the match is a function entry itself); '
              f'{len(problems)} problem(s), {len(notes)} note(s)')
        for line in notes:
            print('note    ' + line)
        for line in problems:
            print('PROBLEM ' + line)
    return 1 if problems else 0


if __name__ == '__main__':
    sys.exit(main())
