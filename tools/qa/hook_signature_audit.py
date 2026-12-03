"""Where the RTX fixes' byte signatures land in a game build, and whether a detour placed there starts at a function's
entry (ADR 0291: one signature matched five bytes into its function for a year and a half).

  python tools/qa/hook_signature_audit.py --source <source folder> --game <game root> [--line X|classic] [--json]

Reads the source tables, PE sections, x64 unwind records and primary vtables without loading a DLL.
For a line-aware source, each live locator must resolve uniquely and every detour must start at a function entry."""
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
                  r'(ScanSign|ScanFunctionEntry|ScanUniqueSignature|FindPatternWildcard)\(\s*(\w+)\s*,\s*'
                  r'(?:\w+::)*(\w+)(?=\s*[,\)])')
MODULE = re.compile(r'(\w+)\s*=\s*GetModuleHandle\w*\(\s*"([^"]+)"')
HOOK = re.compile(r'Setup_Hook\(\s*\w+\s*,\s*(\w+)\s*\)')
CONDITION = re.compile(r'#\s*(ifdef|ifndef|if|elif|else|endif)\b\s*(.*)')
EXECUTABLE = 0x20000000
SELECT = re.compile(r'\b(\w+)\s*=\s*EngineLine::Select(?:<[^>]+>)?\(\s*([\w:]+)\s*,\s*([\w:]+)\s*\)')
LINE_BLOCK = re.compile(r'\bif\s+constexpr\s*\(\s*(!?)EngineLine::IsClassic\s*\)\s*\{')
TABLE = re.compile(r'\bLocator\s+(X|Classic|Shared)\s*\[\s*\]\s*=\s*\{(.*?)\}\s*;', re.S)
PATCH_LOCATOR = re.compile(r'\{\s*"([^"]+)"\s*,\s*"([^"]+)"\s*,\s*"([^"]+)"\s*,\s*"([^"]+)"\s*,'
                           r'\s*(\w+)\s*,\s*(-?\d+)\s*,\s*(\d+)\s*,\s*\{([^{}]+)\}\s*,\s*\{([^{}]+)\}\s*\}')
BYTE_ARRAY = re.compile(r'\b(?:unsigned\s+char|uint8_t|std::uint8_t)\s+(\w+)\s*\[\s*\]\s*=\s*\{([^{}]+)\}\s*;')
INLINE_WILDCARD = re.compile(r'(\w+)\s*=\s*\w+\.FindPatternWildcard\(\s*(\w+)\s*,\s*"([^"]+)"\s*\)')
INLINE_PATCH = re.compile(r'\.FindAndPatch\(\s*"([^"]+)"\s*,\s*(\w+)\s*,\s*"([^"]+)"\s*,')


def byte_list(values: str) -> bytes:
    return bytes(int(token.strip(), 0) for token in values.strip().rstrip(',').split(','))


def selected_values(text: str, line: str) -> dict[str, str]:
    """Identifier -> identifier or integer selected by the same two-argument expression as the module."""
    return {name: (classic if line == 'classic' else x).split('::')[-1] for name, x, classic in SELECT.findall(text)}


def select_blocks(text: str, line: str) -> str:
    """Discard the inactive branch of a brace-delimited EngineLine::IsClassic guard."""
    def block_end(start):
        tokens = re.finditer(r'"(?:[^"\\]|\\.)*"|[{}]', text[start:])
        depth = 1
        for token in tokens:
            depth += (token[0] == '{') - (token[0] == '}')
            if depth == 0:
                return start + token.end()
        raise ValueError('unterminated EngineLine::IsClassic block')

    for match in reversed(list(LINE_BLOCK.finditer(text))):
        end = block_end(match.end())
        enabled = (line == 'classic') != bool(match[1])
        other = re.match(r'\s*else\s*\{', text[end:])
        if other and enabled:
            after = block_end(end + other.end())
            text = text[:end] + ' ' * (after - end) + text[after:]
        if not enabled:
            text = text[:match.start()] + ' ' * (end - match.start()) + text[end:]
    return text


def culling_signatures(text: str, line: str) -> list[dict]:
    arrays = signature_arrays(text)
    tables = dict(TABLE.findall(text))
    if set(tables) != {'X', 'Classic', 'Shared'}:
        raise ValueError('culling_sites.h must declare X, Classic and Shared locator arrays')
    parts = {}
    for key in ('Classic' if line == 'classic' else 'X', 'Shared'):
        table = tables[key]
        if PATCH_LOCATOR.sub('', table).strip(' \t\r\n,'):
            raise ValueError(f'unrecognized locator in culling_sites.h table {key}')
        for patch, module, part, description, name, offset, radius, expected, replacement in PATCH_LOCATOR.findall(table):
            locator = {'name': name, 'description': description, 'signature': arrays[name],
                       'offset': int(offset), 'radius': int(radius), 'expected': byte_list(expected).hex(' '),
                       'replacement': byte_list(replacement).hex(' ')}
            parts.setdefault((patch, module, part), []).append(locator)
    return [dict(file='culling_sites.h', name=part, patch=patch, modules=[module], hook=False, checked=False,
                 locators=locators) for (patch, module, part), locators in parts.items()]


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


def model_vtable_signatures(text: str, values: dict, arrays: dict) -> list[dict]:
    """Read the three prefix guards and the slot expressions used by the file system's primary virtual calls."""
    methods = [('GetSearchPath', 'GET_SEARCH_PATH_VTABLE_INDEX', False), ('OpenEx', 'OPENEX_VTABLE_INDEX', True),
               ('AsyncReadMultipleCreditAlloc', 'ASYNC_READ_MULTIPLE_CREDIT_ALLOC_VTABLE_INDEX', True)]
    arrays = dict(arrays)
    arrays.update((name, byte_list(data).hex(' ')) for name, data in BYTE_ARRAY.findall(text))
    rows = []
    for method, selector, detour in methods:
        name = 'expected' + method + 'Prologue'
        rows.append(dict(file='modelload_fixes.cpp', name=method, modules=['filesystem_stdio.dll', 'filesystem.dll'],
                         hook=detour, checked=True, signature=arrays[values[name]],
                         owner='.?AVCFileSystem_Stdio@@', slot=int(values[selector]), prefix=True))
    return rows


def water_signatures(path: Path, line: str) -> list[dict]:
    """Read the live context slots, call sites and target offsets compiled into Water."""
    source = without_comments(path.read_text(encoding='utf-8'))
    arrays = {}
    for name, body in re.findall(r'constexpr int (\w+)\[\]\s*=\s*\{([^}]+)\}', source):
        values = [int(v.strip(), 0) for v in body.rstrip().rstrip(',').split(',')]
        arrays[name] = ' '.join('??' if n == -1 else f'{n:02x}' for n in values)
    slots = {k: int(v) for k, v in re.findall(r'constexpr int (\w+) = (\d+);', source)}
    variant = 'Classic' if line == 'classic' else 'X'
    sites = [('Context' + variant, 'CMaterialSystem', slots['ContextSlot' + variant]),
             ('Queued', 'CMatQueuedRenderContext', slots['QueueSlot']),
             ('Immediate', 'CMatRenderContext', slots['QueueSlot']),
             ('Append' + variant, None, None), ('Runner', None, None)]
    rows = []
    for name, owner, slot in sites:
        row = {'file': 'rtx_water/water_queue.h', 'name': name, 'signature': arrays[name], 'line': line,
               'modules': ['materialsystem.dll'], 'hook': False, 'checked': False, 'scanner': 'WaterLayout'}
        if owner:
            row.update(owner='.?AV' + owner + '@@', slot=slot, prefix=True)
        else:
            stem = ('Append' if name.startswith('Append') else 'Runner') + variant
            call = ('AppendCall' if name.startswith('Append') else 'RunCall') + variant
            row.update(owner='.?AVCMatQueuedRenderContext@@', slot=slots[stem + 'Slot'],
                       call_site=slots[stem + 'Site'], anchor=arrays[call], body_offset=slots[stem + 'Body'])
        rows.append(row)
    return rows


def source_signatures(folder: Path, line: str | None = None) -> list[dict]:
    """Read the chosen line's scan calls, group locators and vtable guards. Earlier sources use the legacy inventory."""
    def source(path):
        text = x64_text(path.read_text(encoding='utf-8', errors='replace'))
        return select_blocks(text, line) if line else text

    found = []
    shared = {}  # arrays a header defines for the files that include it
    header_values = {}
    for path in sorted(folder.rglob('*.h')) + sorted(folder.rglob('*.hpp')):
        text = source(path)
        shared.update(signature_arrays(text))
        if line:
            shared.update((name, byte_list(value).hex(' ')) for name, value in BYTE_ARRAY.findall(text)
                          if name.endswith(('PrologueX', 'PrologueClassic')))
            header_values.update(selected_values(text, line))
            if path.name == 'water_queue.h':
                found.extend(water_signatures(path, line))
            if path.name == 'culling_sites.h':
                found.extend(culling_signatures(text, line))
    files = {path: source(path) for path in sorted(folder.rglob('*.cpp'))
             if not line or path.relative_to(folder).parts[0] not in ('debug', 'rtx_water')}
    dormant = {}
    for filename, owner in [('culling_fixes.cpp', 'CullingHooks'), ('model_draw_hook.cpp', 'ModelDrawHook')]:
        if not any(re.search(rf'\b{owner}::Instance\(\)\s*\.\s*Initialize\s*\(', text) for text in files.values()):
            dormant[filename] = f'{owner}::Instance().Initialize() has no caller'
    for path, text in files.items():
        own = signature_arrays(text)
        arrays = dict(shared, **own)
        values = {}
        if line:
            values = dict(header_values, **selected_values(text, line))
            for name, value in values.items():
                if value in arrays:
                    arrays[name] = arrays[value]
        for alias, target in ALIAS.findall(text):
            if target in arrays:
                arrays[alias] = arrays[target]
                own[alias] = arrays[target]
        modules = {}
        for variable, name in MODULE.findall(text):
            modules.setdefault(variable, []).append(name)  # a fallback name follows the first one
        hooked = set(HOOK.findall(text))
        used = {}
        previous = {}
        if line:
            for scanner in (INLINE_WILDCARD, INLINE_PATCH):
                for name, module, pattern in scanner.findall(text):
                    if not TOKENS.fullmatch(pattern):
                        raise ValueError(f'{path.name}: invalid inline pattern for {name}')
                    arrays[name] = pattern
                    used[name] = [(tuple(modules[module]), False, False, None, 0, 'FindPatternWildcard')]
        for variable, scanner, module, name in SCAN.findall(text):
            if name not in arrays:
                if line and module in modules:
                    raise ValueError(f'{path.name}: no selected byte array for {scanner}({module}, {name})')
                continue
            checked = scanner == 'ScanFunctionEntry'
            # A second entry scan assigned to the same function variable is its conditional fallback.
            fallback, order = None, 0
            if checked and variable:
                candidates = previous.setdefault((module, variable), [])
                if name not in candidates:
                    candidates.append(name)
                order = candidates.index(name)
                if order:
                    fallback = candidates[0]
            use = (tuple(modules.get(module, ())), variable in hooked, checked, fallback, order, scanner)
            if use not in used.setdefault(name, []):
                used[name].append(use)
        for name, signature in arrays.items():
            if name not in used and (line or name not in own):
                continue
            for names, hook, checked, fallback, order, scanner in used.get(name) or [((), False, False, None, 0, None)]:
                row = dict(file=path.relative_to(folder).as_posix(), name=name, signature=signature, modules=list(names),
                           hook=hook, checked=checked)
                if line:
                    if path.name in dormant:
                        row['inactive'] = dormant[path.name]
                    if fallback:
                        row['fallback_for'] = fallback
                        row['fallback_order'] = order
                    if not names:
                        raise ValueError(f'{path.name}: no module for {name}')
                    row['scanner'] = scanner
                    if name == 'blendIndicesTypeSig':
                        row.update(byte_offset=int(values['blendIndicesTypeOffset']), expected='04')
                    if name == 'mdlCacheFlushAllSignature':
                        row.update(owner='.?AVCMDLCache@@', slot=int(values['mdlCacheFlushAllSlot']))
                found.append(row)
        if line and path.name == 'modelload_fixes.cpp':
            found.extend(model_vtable_signatures(text, values, arrays))
    if line:
        for row in found:
            row['line'] = line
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
        self.base = struct.unpack_from('<Q', data, optional + 24)[0]
        self.header_size = struct.unpack_from('<I', data, optional + 60)[0]
        count = struct.unpack_from('<H', data, header + 6)[0]
        table = optional + struct.unpack_from('<H', data, header + 20)[0]
        self.sections = []
        for index in range(count):
            _, virtual, rva, raw, offset = struct.unpack_from('<8sIIII', data, table + index * 40)
            self.sections.append((rva, max(virtual, raw), raw, offset, struct.unpack_from('<I', data, table + index * 40 + 36)[0]))
        rva, size = struct.unpack_from('<II', data, optional + 112 + 3 * 8)
        start = self.offset(rva) if size else None
        records = list(struct.iter_unpack('<III', data[start:start + size])) if start is not None else []
        self.functions = sorted((begin, end) for begin, end, _ in records)
        self.begins = {begin for begin, _ in self.functions}
        self.chained = set()
        for begin, _, unwind in records:
            offset = self.offset(unwind)
            if unwind & 1 or (offset is not None and data[offset] & 0x20):  # UNW_FLAG_CHAININFO
                self.chained.add(begin)

    def offset(self, rva: int):
        for base, span, raw, offset, _ in self.sections:
            if base <= rva < base + span and rva - base < raw:
                return offset + rva - base
        return None

    def section_bytes(self, rva: int, size: int, executable=False) -> bytes:
        for base, _, raw, offset, flags in self.sections:
            if base <= rva and rva + size <= base + raw and (not executable or flags & EXECUTABLE):
                start = offset + rva - base
                return self.data[start:start + size]
        return b''

    def search(self, pattern: re.Pattern, executable: bool) -> list[int]:
        """Bounded section searches, including overlapping matches."""
        found = []
        sections = self.sections if executable else [(0, 0, self.header_size, 0, 0), *self.sections]
        for base, _, raw, offset, flags in sections:
            if executable and not flags & EXECUTABLE:
                continue
            start, end = offset, offset + raw
            while (match := pattern.search(self.data, start, end)) is not None:
                found.append(base + match.start() - offset)
                start = match.start() + 1
        return sorted(found)

    def matches(self, signature: str, executable: bool = True) -> list[int]:
        pattern = b''.join(b'.' if token.startswith('?') else re.escape(bytes([int(token, 16)])) for token in signature.split())
        return self.search(re.compile(pattern, re.S), executable)

    def slot_targets(self, owner: str, slot: int, subobject_offset: int = 0) -> list[int]:
        """Find the MSVC x64 vtable of an exact RTTI class and base subobject, then read its slot."""
        def refs(value):
            return self.search(re.compile(re.escape(value)), False)

        targets = []
        for name in refs(owner.encode('ascii') + b'\0'):
            if name < 16:
                continue
            for type_ref in refs(struct.pack('<I', name - 16)):
                locator = type_ref - 12
                record = self.section_bytes(locator, 24)
                if len(record) != 24:
                    continue
                version, subobject, _, _, _, self_rva = struct.unpack('<6I', record)
                if version != 1 or subobject != subobject_offset or self_rva != locator:
                    continue
                for meta in refs(struct.pack('<Q', self.base + locator)):
                    size = 8 * (slot + 1)
                    table = self.section_bytes(meta + 8, size)
                    if len(table) != size:
                        continue
                    for (pointer,) in struct.iter_unpack('<Q', table):
                        target = pointer - self.base
                        if not self.section_bytes(target, 1, executable=True):
                            break
                    else:
                        targets.append(target)
        return targets

    def place(self, rva: int) -> tuple[str, int | None]:
        """('entry', None), ('inside', bytes after the function's begin) or ('unlisted', None): no unwind data there."""
        if rva in self.begins:
            return 'entry', None
        for begin, end in self.functions:
            if begin < rva < end:
                return 'inside', rva - begin
        return 'unlisted', None


def game_bins(game: Path) -> list[Path]:
    """The folders that hold the game's 64-bit DLLs: bin\\win64, and on the main, prerelease and dev branches
    also garrysmod\\bin\\win64, where client.dll, server.dll, menusystem.dll and lua_shared.dll are (ADR 0308)."""
    return [folder for folder in (game / 'bin' / 'win64', game / 'garrysmod' / 'bin' / 'win64') if folder.is_dir()]


def detect_line(folders: list[Path]) -> str:
    path = next((folder / 'vstdlib.dll' for folder in folders if (folder / 'vstdlib.dll').is_file()), None)
    data = path.read_bytes() if path else b''
    versions = [line for name, line in [(b'VEngineCvar007\0', 'X'), (b'VEngineCvar004\0', 'classic')] if name in data]
    if len(versions) != 1:
        raise ValueError('vstdlib.dll must contain exactly one recognized cvar interface name')
    return versions[0]


def culling_result(row: dict, image: Image, result: dict, reserved: list[tuple[int, int]]) -> None:
    result['attempts'] = []
    for locator in row['locators']:
        matches = image.matches(locator['signature'])
        expected = bytes.fromhex(locator['expected'])
        replacement = bytes.fromhex(locator['replacement'])
        if len(expected) < len(replacement) or expected.startswith(replacement):
            raise ValueError(f"invalid expected/replacement bytes for {locator['name']}")
        offset, radius = locator['offset'], locator['radius']
        targets = {start + delta for start in matches for delta in range(offset - radius, offset + radius + 1)
                   if image.section_bytes(start + delta, len(expected), executable=True) == expected}
        result['attempts'].append(dict(locator=locator['name'], matches=len(matches), validated=sorted(targets)))
        if len(targets) != 1 or (row['line'] == 'classic' and len(matches) != 1):
            continue
        target, = targets
        if any(start < target + len(replacement) and target < end for start, end in reserved):
            result['attempts'][-1]['overlap'] = True
            continue
        result.update(locator=locator['name'], matches=len(matches), target=target, size=len(replacement),
                      expected=locator['expected'], replacement=locator['replacement'], place=image.place(target)[0])
        if len(matches) == 1:
            result['rva'] = matches[0]
        return
    result['error'] = ('validated target overlaps another declared target'
                       if any(a.get('overlap') for a in result['attempts'])
                       else 'no locator selected one target with the expected bytes')


def line_result(row: dict, image: Image, result: dict) -> None:
    if 'slot' in row:
        targets = image.slot_targets(row['owner'], row['slot'])
        result['slot_targets'] = targets
        if len(targets) != 1:
            result['error'] = f"slot {row['slot']} has {len(targets)} primary-table targets"
            return
    pattern = row['signature']
    if 'call_site' in row:
        site = targets[0] + row['call_site']
        tokens = row['anchor'].split()
        code = image.section_bytes(site, len(tokens) + 4, executable=True)
        if len(code) != len(tokens) + 4 or any(
                not t.startswith('?') and int(t, 16) != b for t, b in zip(tokens, code)):
            result.update(matches=0, error='active context method has a different queue call')
            return
        destination = site + len(code) + struct.unpack_from('<i', code, len(tokens))[0]
        at = destination + row['body_offset']
        tokens = pattern.split()
        code = image.section_bytes(at, len(tokens), executable=True)
        if len(code) != len(tokens) or any(not t.startswith('?') and int(t, 16) != b for t, b in zip(tokens, code)):
            result.update(matches=0, error='active context queue call reaches a different implementation')
            return
        result.update(matches=1, rva=at, place='linked from active context', method=targets[0], callee=destination)
        return
    if row.get('prefix'):
        tokens = pattern.split()
        prefix = image.section_bytes(targets[0], len(tokens), executable=True)
        found = targets if len(prefix) == len(tokens) and all(
            token.startswith('?') or int(token, 16) == byte for byte, token in zip(prefix, tokens)) else []
    else:
        if row.get('scanner') == 'ScanSign':
            pattern = pattern.replace('??', '? ?')  # this scanner advances once per question mark
        scanner = row.get('scanner')
        found = image.matches(pattern, executable=scanner in ('ScanUniqueSignature', 'ScanFunctionEntry', 'WaterLayout'))
    result['matches'] = len(found)
    if len(found) != 1:
        result['error'] = f'expected 1 match, found {len(found)}'
        return
    address, = found
    kind, after = image.place(address)
    if address in image.chained:
        kind = 'chained unwind fragment'
    result.update(rva=address, place=kind, bytes_after_entry=after)
    if not image.section_bytes(address, len(pattern.split()), executable=True):
        result['error'] = 'match outside executable code'
    elif 'slot' in row and found != targets:
        result['error'] = f"match differs from primary vtable slot {row['slot']}"
    elif (row['hook'] or row['checked']) and kind != 'entry':
        result['error'] = f'match has no verified function entry ({kind})'
    elif 'byte_offset' in row:
        target = address + row['byte_offset']
        expected = bytes.fromhex(row['expected'])
        result.update(target=target, expected=row['expected'])
        if image.section_bytes(target, len(expected), executable=True) != expected:
            result['error'] = f'patch byte at {target:#x} differs from {row["expected"]}'


def finish_line_audit(rows: list[dict], image_for) -> None:
    """Check group overlap/completeness and distinguish an unused detour fallback from an active scan."""
    groups, alternatives = {}, {}
    for row in rows:
        result, = row['results']
        if 'patch' in row:
            groups.setdefault(row['patch'], []).append(row)
        elif row['checked'] and 'inactive' not in row:
            site = (row['file'], result['module'], row.get('fallback_for', row['name']))
            alternatives.setdefault(site, []).append(row)
    for candidates in alternatives.values():
        if len(candidates) < 2:
            continue
        candidates.sort(key=lambda row: row.get('fallback_order', 0))
        selected = next((row for row in candidates if 'error' not in row['results'][0]), None)
        detour = any(row['hook'] for row in candidates)
        if selected is None:
            primary, *fallbacks = candidates
            reasons = [f"{row['name']} ({row['results'][0]['error']})" for row in candidates]
            primary['results'][0]['error'] = 'no usable entry candidate: ' + ', '.join(reasons)
            primary['hook'] = detour
            for row in fallbacks:
                row['inactive'] = f"{row['results'][0]['error']}; unresolved with {primary['name']}"
            continue
        selected['hook'] = detour
        for row in candidates:
            if row.get('fallback_order', 0) < selected.get('fallback_order', 0):
                row['inactive'] = f"{row['results'][0]['error']}; using {selected['name']}"
            elif row is not selected:
                row['inactive'] = f"{selected['name']} already resolved"
    reserved = {}
    for parts in groups.values():
        spans = []
        for part in parts:
            result, = part['results']
            if 'error' in result:
                continue
            module = result['module']
            unavailable = reserved.get(module, []) + [(a, b) for m, a, b in spans if m == module]
            culling_result(part, image_for(module), result, unavailable)
            if 'target' in result:
                spans.append((module, result['target'], result['target'] + result['size']))
        complete = all('error' not in part['results'][0] for part in parts)
        for part in parts:
            part['group_resolved'] = complete
        if complete:
            for module, begin, end in spans:
                reserved.setdefault(module, []).append((begin, end))


def audit(source: Path, game_bin: Path | list[Path], line: str | None = None) -> list[dict]:
    images = {}
    folders = [game_bin] if isinstance(game_bin, Path) else list(game_bin)

    def image(name):
        key = name.lower()
        if key not in images:
            path = next((folder / name for folder in folders if (folder / name).is_file()), None)
            images[key] = Image(path) if path else None
        return images[key]

    signatures = source_signatures(source, line)
    if line and not signatures:
        raise ValueError('no line-aware sites found in the source folder')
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
                    row['results'].append({'module': module, 'missing': True, 'error': 'this game has no such module'})
                continue
            if line:
                result = {'module': module}
                if 'patch' not in entry:
                    line_result(entry, loaded, result)
                row['results'].append(result)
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
    if line:
        finish_line_audit(rows, image)
    return rows


def findings(rows: list[dict]) -> tuple[list[str], list[str]]:
    """(problems, notes). A detour placed inside a function is a problem. A signature that matches nothing, a module
    the game lacks, and a match the module's own entry check refuses are notes: that scan gives the module nothing."""
    problems, notes = [], []
    for row in rows:
        if 'line' in row:
            result, = row['results']
            if 'error' in result and not row.get('inactive'):
                where = f"{row['name']} ({row['file']}) in {result['module']}"
                group = f"; entire {row['patch']} unresolved" if 'patch' in row else ''
                problems.append(f"{where}: {result['error']}{group}")
            continue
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


def print_line_audit(rows: list[dict], line: str, problems: list[str]) -> None:
    print(f'Engine line: {line}')
    live, detours, groups = 0, 0, {}
    for row in rows:
        result, = row['results']
        label = f"{row['file']} / {row['name']} in {result['module']}"
        if row.get('inactive'):
            print(f"inactive {label}: {row['inactive']}")
            continue
        live += 1
        detours += row['hook']
        if 'patch' in row:
            groups[row['patch']] = row['group_resolved']
            label = f"{row['patch']} / {label}"
        if 'error' in result:
            print(f"FAILED {label}: {result['error']}")
            continue
        kind = 'detour' if row['hook'] else 'patch' if 'patch' in row or 'byte_offset' in row else 'scan'
        print(f"{kind:6} {label}: {result['matches']} match(es)"
              + (f", locator {result['locator']}" if 'locator' in result else '')
              + (f", RVA {result['rva']:#x}" if 'rva' in result else '')
              + (f", target {result['target']:#x} (expected {result['expected']})" if 'target' in result else '')
              + (f", {row['owner']} primary slot {row['slot']}" if 'slot' in row else '')
              + f", {result['place']}")
    print(f"{live} live sites, {detours} detours, {sum(groups.values())}/{len(groups)} complete patch groups; "
          f"{len(problems)} problem(s)")
    for problem in problems:
        print('PROBLEM ' + problem)


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    parser.add_argument('--source', type=Path, required=True, help="the patched fixes' source folder (a build's <Work>\\fixes\\source)")
    parser.add_argument('--game', type=Path, required=True,
                        help='a Garry\'s Mod root; its bin\\win64 is read, and garrysmod\\bin\\win64 where the game has one')
    parser.add_argument('--line', choices=('X', 'classic'), help='expected SDK line (classic covers public and dev)')
    parser.add_argument('--json', action='store_true')
    args = parser.parse_args(argv)
    if not args.source.is_dir() or not (args.game / 'bin' / 'win64').is_dir():
        print('hook_signature_audit: --source must be a folder and --game a game root with bin\\win64', file=sys.stderr)
        return 2
    folders = game_bins(args.game)
    line = None
    try:
        if args.line or (args.source / 'engine_line.h').is_file() or (args.source / 'water_queue.h').is_file():
            line = detect_line(folders)
            if args.line and line != args.line:
                raise ValueError(f'game cvar interface identifies {line}, --line requested {args.line}')
        rows = audit(args.source, folders, line)
    except (OSError, ValueError, KeyError, struct.error) as error:
        print(f'hook_signature_audit: {error}', file=sys.stderr)
        return 2
    problems, notes = findings(rows)
    if args.json:
        print(json.dumps({'line': line, 'signatures': rows, 'problems': problems, 'notes': notes}, indent=1))
    elif line:
        print_line_audit(rows, line, problems)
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
