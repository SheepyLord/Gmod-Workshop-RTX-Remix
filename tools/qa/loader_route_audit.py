"""Check a Garry's Mod install for the two 64-bit loader start-up routes without running the game."""
import argparse
import json
import stat
import struct
import sys
from pathlib import Path, PureWindowsPath
from typing import NamedTuple

REPO = Path(__file__).resolve().parents[2]
EXPORTS = REPO / 'loader' / 'proxy' / 'generated'
BIN = Path('bin/win64')
GAME_BIN = Path('garrysmod') / BIN
ENTRY_NAMES = ('gmod.exe', 'gmod_win64.exe')
KNOWN_DLLS = r'SYSTEM\CurrentControlSet\Control\Session Manager\KnownDLLs'
PATCH_SIZE = 14
MAX_JUMPS = 8


class Section(NamedTuple):
    name: str
    rva: int
    size: int
    raw: int
    raw_size: int
    flags: int


class Image:
    """Translate on-disk PE32+ data to RVAs. Other machines need only an identity for the report."""

    def __init__(self, path: Path):
        self.name = path.name
        self.data = data = path.read_bytes()
        try:
            pe, = struct.unpack_from('<I', data, 0x3c)
            if data[:2] != b'MZ' or data[pe:pe + 4] != b'PE\0\0':
                raise ValueError(f'{self.name} has no PE signature')
            self.machine, count, _, _, _, opt_size, self.flags = struct.unpack_from('<HHIIIHH', data, pe + 4)
            opt = pe + 24
            self.magic, = struct.unpack_from('<H', data, opt)
            if opt_size < 2 or opt + opt_size > len(data) or self.magic not in (0x10b, 0x20b):
                raise ValueError(f'{self.name} has an invalid PE optional header')
            self.amd64 = self.machine == 0x8664 and self.magic == 0x20b
            if not self.amd64:
                return
            if opt_size < 112:
                raise ValueError(f'{self.name} has a short PE32+ header')
            self.entry, = struct.unpack_from('<I', data, opt + 16)
            self.base, = struct.unpack_from('<Q', data, opt + 24)
            self.size, self.headers = struct.unpack_from('<II', data, opt + 56)
            dirs, = struct.unpack_from('<I', data, opt + 108)
            if 112 + 8 * dirs > opt_size or self.headers > min(self.size, len(data)) or not self.size:
                raise ValueError(f'{self.name} has invalid image or directory sizes')
            self.directories = list(struct.iter_unpack('<II', data[opt + 112:opt + 112 + 8 * dirs]))
            self.sections = []
            for index in range(count):
                at = opt + opt_size + 40 * index
                name, virtual, rva, raw_size, raw = struct.unpack_from('<8sIIII', data, at)
                flags, = struct.unpack_from('<I', data, at + 36)
                if raw_size and raw + raw_size > len(data):
                    raise ValueError(f'{self.name} has truncated section data at file offset {raw:#x}')
                self.sections.append(Section(name.rstrip(b'\0').decode('ascii', 'replace'), rva,
                                             max(virtual, raw_size), raw, raw_size, flags))
        except struct.error as error:
            raise ValueError(f'{self.name} has truncated PE headers') from error

    def identity(self):
        machine = {0x8664: 'AMD64', 0x14c: 'I386', 0xaa64: 'ARM64'}.get(self.machine, 'machine')
        kind = 'PE32+' if self.magic == 0x20b else 'PE32'
        return f'{machine} ({self.machine:#06x}), {kind}, {len(self.data)} bytes'

    def is_executable(self):
        return self.amd64 and bool(self.flags & 0x0002) and not self.flags & 0x2000

    def section(self, rva):
        if 0 < rva < self.size:
            return next((s for s in self.sections if s.rva <= rva < s.rva + s.size), None)
        return None

    def span(self, rva):
        """File offset and number of readable bytes at this RVA, bounded by file, section and image."""
        if 0 < rva < self.headers:
            return rva, self.headers - rva
        section = self.section(rva)
        if section and rva - section.rva < section.raw_size:
            delta = rva - section.rva
            return section.raw + delta, min(section.raw_size - delta, self.size - rva)
        raise ValueError(f'{self.name} has no file data at RVA {rva:#x}')

    def offset(self, rva, length):
        offset, remaining = self.span(rva)
        if length > remaining:
            raise ValueError(f'{self.name} has only {remaining} readable bytes at RVA {rva:#x}, needs {length}')
        return offset

    def unpack(self, fmt, rva):
        fmt = '<' + fmt
        return struct.unpack_from(fmt, self.data, self.offset(rva, struct.calcsize(fmt)))

    def string(self, rva):
        offset, length = self.span(rva)
        end = self.data.find(b'\0', offset, offset + length)
        if end <= offset or not self.data[offset:end].isascii():
            raise ValueError(f'{self.name} has an invalid PE name at RVA {rva:#x}')
        return self.data[offset:end].decode('ascii')

    def directory(self, index):
        rva, size = self.directories[index] if index < len(self.directories) else (0, 0)
        if bool(rva) != bool(size) or rva + size > self.size:
            raise ValueError(f'{self.name} has an invalid data directory {index} at RVA {rva:#x}')
        return rva, size

    def imports(self, delay=False):
        """DLL name -> (descriptor RVA, lookup table RVA) pairs. Leave unrelated thunks unread."""
        start, size = self.directory(13 if delay else 1)
        result = {}
        width = 32 if delay else 20
        for at in range(start, start + size - width + 1, width):
            fields = self.unpack('8I' if delay else '5I', at)
            if not any(fields):
                return result
            if delay:
                attrs, name, _, iat, lookup = fields[:5]
                # Older delay descriptors use VAs. Current descriptors (attribute bit 0) use RVAs.
                base = 0 if attrs & 1 else self.base
                name, lookup = name - base, (lookup or iat) - base
            else:
                lookup, _, _, name, iat = fields
                lookup = lookup or iat
            result.setdefault(self.string(name).lower(), []).append((at, lookup))
        if size:
            raise ValueError(f'{self.name} has an unterminated import directory at RVA {start:#x}')
        return result

    def symbols(self, descriptors):
        result = []
        for _, lookup in descriptors:
            start, length = self.span(lookup)
            for at in range(start, start + length - 7, 8):
                value, = struct.unpack_from('<Q', self.data, at)
                if not value:
                    break
                if value & (1 << 63):
                    result.append(value & 0xffff)
                else:
                    result.append(self.string(value + 2))  # skip the two-byte name hint
            else:
                raise ValueError(f'{self.name} has an unterminated import table at RVA {lookup:#x}')
        return result

    def export(self, wanted):
        start, size = self.directory(0)
        if not size:
            return None
        if size < 40:
            raise ValueError(f'{self.name} has a short export directory at RVA {start:#x}')
        functions, count, addresses, names, ordinals = self.unpack('5I', start + 20)
        if functions:
            self.offset(addresses, 4 * functions)
        if count:
            self.offset(names, 4 * count)
            self.offset(ordinals, 2 * count)
        for index in range(count):
            name, = self.unpack('I', names + index * 4)
            if self.string(name) == wanted:
                slot, = self.unpack('H', ordinals + index * 2)
                if slot >= functions:
                    raise ValueError(f'{self.name} has an invalid export index {slot} for {wanted}')
                rva, = self.unpack('I', addresses + slot * 4)
                return rva or None
        return None

    def past_jumps(self, start):
        """Return the visited RVAs and a refusal, if any. FF 25 slots hold VAs at the preferred base on disk."""
        path = [start]
        while True:
            at = path[-1]
            section = self.section(at)
            if not section or not section.flags & 0x20000000:
                return path, f'RVA {at:#x} is outside executable sections'
            try:
                first, = self.unpack('B', at)
                if first == 0xe9:
                    disp, = self.unpack('i', at + 1)
                    target = at + 5 + disp
                elif first == 0xff and self.unpack('B', at + 1) == (0x25,):
                    disp, = self.unpack('i', at + 2)
                    slot = at + 6 + disp
                    address, = self.unpack('Q', slot)
                    target = address - self.base
                else:
                    return path, None
            except ValueError as error:
                return path, str(error)
            if not 0 < target < self.size:
                return path, f'jump from {at:#x} leaves the image (target VA {self.base + target:#x})'
            if len(path) - 1 == MAX_JUMPS:
                return path, f'more than {MAX_JUMPS} leading jumps'
            if target in path:
                return path, f'jump from {at:#x} revisits RVA {target:#x}'
            path.append(target)

    def exception_entry(self, target):
        start, size = self.directory(3)
        if size % 12:
            raise ValueError(f'{self.name} has a partial exception-table entry')
        for at in range(start, start + size, 12):
            begin, end, _ = self.unpack('III', at)
            if begin <= target < end:
                if end > self.size:
                    raise ValueError(f'{self.name} has an exception entry ending outside the image at {end:#x}')
                return begin, end
        return None


def fact(label, ok, evidence, **details):
    return dict(check=label, ok=ok, evidence=evidence, **details)


def proxy_exports(path):
    try:
        rows = json.loads(path.read_text(encoding='utf-8'))
        exports = {}
        for row in rows:
            ordinal, names = row['ordinal'], row['names']
            if (type(ordinal) is not int or not 1 <= ordinal <= 65535 or not isinstance(names, list)
                    or not all(isinstance(name, str) and name for name in names)):
                raise ValueError('invalid ordinal or names')
            exports[ordinal] = names  # one ordinal may have several names, or none
        if not exports:
            raise ValueError('empty export list')
        return exports
    except (ValueError, KeyError, TypeError) as error:
        raise ValueError(f'{path}: {error}') from error


def symbol_names(symbols, exports):
    labels = []
    for symbol in symbols:
        if isinstance(symbol, int):
            names = ', '.join(exports.get(symbol, []))
            labels.append(f'#{symbol} ({names})' if names else f'#{symbol}')
        else:
            labels.append(symbol)
    return ', '.join(labels)


def import_checks(image, where, dll, exports):
    static = image.imports().get(dll.lower(), []) if image else []
    delay = image.imports(delay=True).get(dll.lower(), []) if image else []
    descriptors = [rva for rva, _ in static]
    evidence = f'{len(static)} static import descriptor(s)'
    if static:
        evidence += ' at RVA ' + ', '.join(hex(rva) for rva in descriptors)
    if delay:
        evidence += ', delay import at RVA ' + ', '.join(hex(rva) for rva, _ in delay)
    if image is None:
        evidence = 'no eligible AMD64 image'
    imported = fact(f'{where} static {dll} import', bool(static), evidence, descriptor_rvas=descriptors,
                    delay_descriptor_rvas=[rva for rva, _ in delay])
    regular = image.symbols(static) if static else []
    delayed = image.symbols(delay) if delay else []
    symbols = regular + delayed
    supported = set(exports) | {name for names in exports.values() for name in names}
    missing = [s for s in symbols if s not in supported]
    coverage = f'{len(symbols) - len(missing)}/{len(symbols)} covered'
    if regular:
        coverage += ', static imports ' + symbol_names(regular, exports)
    if delayed:
        coverage += ', delay imports ' + symbol_names(delayed, exports)
    if missing:
        coverage += ', missing ' + symbol_names(missing, exports)
    if not static and not delay:
        coverage += f', no {dll} import to check'
    return [imported, fact(f'{where} {dll} proxy exports', bool(static or delay) and not missing, coverage,
                           static_imports=regular, delay_imports=delayed, missing=missing)]


def entry_point(image, where):
    label = f'{where} entry point'
    if image is None:
        return fact(label, False, 'no eligible AMD64 executable')
    rva = image.entry
    section = image.section(rva)
    remaining = max(0, image.size - rva)
    executable = bool(section and section.flags & 0x20000000)
    place = section.name if section else 'no section'
    evidence = (f'RVA {rva:#x} in {place}, executable={executable}, '
                f'{remaining} bytes to image end {image.size:#x} (need {PATCH_SIZE})')
    return fact(label, executable and remaining >= PATCH_SIZE, evidence, rva=rva, available_bytes=remaining)


def launcher_code(image):
    label = 'LauncherMain exception-table coverage'
    export = image.export('LauncherMain') if image else None
    found = fact('LauncherMain export', export is not None,
                 f'export RVA {export:#x}' if export else 'no named export in an eligible image', export_rva=export)
    if export is None:
        return [found, fact(label, False, 'no LauncherMain address to check')]
    start, size = image.directory(0)
    if start <= export < start + size:
        return [found, fact(label, False, f'export RVA {export:#x} forwards to {image.string(export)}')]
    path, problem = image.past_jumps(export)
    target = path[-1]
    evidence = 'RVA ' + ' -> '.join(hex(at) for at in path) + f' ({len(path) - 1} jumps)'
    if problem:
        return [found, fact(label, False, f'{evidence}, {problem}', jump_path=path, target_rva=None)]
    entry = image.exception_entry(target)
    remaining = entry[1] - target if entry else 0
    span = f'entry [{entry[0]:#x}, {entry[1]:#x})' if entry else 'no covering exception-table entry'
    evidence += f', target RVA {target:#x}, {span}, {remaining} bytes available (need {PATCH_SIZE})'
    checks = [found, fact(label, remaining >= PATCH_SIZE, evidence, jump_path=path, target_rva=target,
                          exception_entry=entry, available_bytes=remaining)]
    # A1 asks about a covering entry and up to eight jumps. Identify actual images where the
    # current bootstrap.cpp could make a different decision from those static criteria.
    if remaining >= PATCH_SIZE:
        differences = []
        if len(path) - 1 > 2:
            differences.append(f'{len(path) - 1} jumps, past_jumps follows two')
        if target != entry[0]:
            differences.append(f'target {target:#x} is inside the entry, function_spans requires its start {entry[0]:#x}')
        if differences:
            checks.append(fact('LauncherMain in the current proxy', False, ', '.join(differences), advisory=True))
    return checks


def known_dlls():
    try:
        import winreg
    except ImportError as error:
        raise ValueError('--windows needs the Windows winreg module') from error
    matches = {'winmm.dll': [], 'wsock32.dll': []}
    try:
        access = winreg.KEY_READ | winreg.KEY_WOW64_64KEY
        with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, KNOWN_DLLS, 0, access) as key:
            count = winreg.QueryInfoKey(key)[1]
            for index in range(count):
                name, value, _ = winreg.EnumValue(key, index)
                filename = PureWindowsPath(value).name.lower() if isinstance(value, str) else ''
                for dll, entries in matches.items():
                    forms = {dll, dll.removesuffix('.dll')}
                    if name.lower() in forms or filename in forms:
                        entries.append(f'{name}={value}')
    except OSError as error:
        raise OSError(f'cannot read HKLM\\{KNOWN_DLLS}: {error}') from error
    return {dll: fact(f'{dll} outside KnownDLLs', not entries,
                      f'HKLM\\{KNOWN_DLLS}, ' + (', '.join(entries) if entries else f'absent from {count} values'))
            for dll, entries in matches.items()}


def files_in(folder, required=False):
    try:
        paths = sorted(folder.iterdir())
    except FileNotFoundError:
        if required:
            raise
        return {}
    return {p.name.lower(): p for p in paths
            if p.suffix.lower() in ('.exe', '.dll') and stat.S_ISREG(p.stat().st_mode)}


def local_dependencies(image, files, launcher, game, caller):
    local = []
    early = []
    for name in image.imports():
        path = files.get(name)
        if path is None or path == launcher or path.suffix.lower() != '.dll':
            continue
        relative = path.relative_to(game).as_posix()
        local.append(relative)
        dependency = Image(path)
        if dependency.amd64 and 'wsock32.dll' in dependency.imports():
            early.append(relative)
    evidence = f'{len(local)} same-folder static DLL(s) checked'
    if local:
        evidence += f' ({", ".join(local)})'
    evidence += f', {len(early)} import WSOCK32.dll'
    if early:
        evidence += f' ({", ".join(early)}), check which WSOCK32.dll maps first'
    return fact(f'{caller} early WSOCK32.dll dependencies', not early, evidence,
                advisory=True, local_imports=local, importing_wsock32=early)


def failures(checks):
    return [f'{row["check"]} ({row["evidence"]})' for row in checks if not row['ok'] and not row.get('advisory')]


def route(checks, success, problems, registry):
    if registry:
        checks.append(registry)
        if not registry['ok']:
            problems.extend(failures([registry]))
    return dict(available=not problems, reason=', '.join(problems) if problems else success, checks=checks)


def entry_route(candidates, registry):
    winmm = proxy_exports(EXPORTS / 'exports.json')
    eligible = {name: image for name, image in candidates.items() if image.is_executable()}
    evidence = ', '.join(eligible) or 'no AMD64 gmod.exe or gmod_win64.exe in bin/win64'
    rejected = [f'{name} ({image.identity()})' for name, image in candidates.items() if name not in eligible]
    if rejected:
        evidence += ', ineligible: ' + ', '.join(rejected)
    entry_checks = [fact('AMD64 entry executable', bool(eligible), evidence, files=list(eligible))]
    usable = []
    problems = []
    for where, image in (eligible or {'bin/win64': None}).items():
        checks = import_checks(image, where, 'WINMM.dll', winmm) + [entry_point(image, where)]
        entry_checks.extend(checks)
        if all(row['ok'] for row in checks):
            usable.append(where)
        else:
            problems.extend(failures(checks))
    if not eligible:
        problems = [evidence]
    return route(entry_checks, ', '.join(usable), [] if usable else problems, registry)


def launcher_route(path, caller_check, dependencies, registry):
    wsock32 = proxy_exports(EXPORTS / 'wsock32' / 'exports.json')
    image = Image(path) if path else None
    where = (BIN / 'launcher.dll').as_posix()
    launcher_checks = [fact(f'{where} AMD64 image', bool(image and image.amd64),
                            image.identity() if image else 'absent')]
    if not launcher_checks[0]['ok']:
        image = None
    launcher_checks.extend(import_checks(image, where, 'WSOCK32.dll', wsock32))
    launcher_checks.extend(launcher_code(image))
    launcher_checks.append(caller_check)
    problems = failures(launcher_checks if image else [launcher_checks[0], caller_check])
    launcher_checks.extend(dependencies or [fact('Same-folder WSOCK32.dll dependencies', False, 'no caller to inspect')])
    return route(launcher_checks, f'{where} via {", ".join(caller_check["files"])}', problems, registry)


def audit(game: Path, windows=False):
    root_files = files_in(game, required=True)
    bin_files = files_in(game / BIN)
    game_bin_files = files_in(game / GAME_BIN)
    registry = known_dlls() if windows else {}
    launcher = bin_files.get('launcher.dll')
    layout = {p: fact(p, False, 'absent') for p in ((BIN / 'gmod.exe').as_posix(), 'gmod_win64.exe')}

    candidates = {}
    callers = []
    dependencies = []
    scanned = x64 = 0
    for folder, files in ((Path('.'), root_files), (BIN, bin_files)):
        for name, path in files.items():
            if not name.endswith('.exe'):
                continue
            image = Image(path)
            scanned += 1
            relative = (folder / path.name).as_posix()
            if relative.lower() in layout:
                layout[relative.lower()] = fact(relative, True, image.identity(),
                                                machine=image.machine, size=len(image.data))
            if folder == BIN and name in ENTRY_NAMES:
                candidates[relative] = image
            if image.is_executable():
                x64 += 1
                if b'launcher.dll' in image.data and b'LauncherMain' in image.data:
                    callers.append(relative)
                    dependencies.append(local_dependencies(image, files, launcher, game, relative))
    for name in ('client.dll', 'lua_shared.dll'):
        paths = [files[name].relative_to(game).as_posix() for files in (bin_files, game_bin_files) if name in files]
        layout[name] = fact(name, bool(paths), ', '.join(paths) or 'absent from both folders', paths=paths)
    caller_evidence = (f'{len(callers)} with both ASCII strings launcher.dll and LauncherMain '
                       f'among {x64} AMD64 executables ({scanned} .exe files)')
    if callers:
        caller_evidence += ', ' + ', '.join(callers)
    caller_check = fact('AMD64 launcher caller', bool(callers), caller_evidence, files=callers)
    entry = entry_route(candidates, registry.get('winmm.dll'))
    launch = launcher_route(launcher, caller_check, dependencies, registry.get('wsock32.dll'))
    selected = 'entry' if entry['available'] else 'launcher' if launch['available'] else None
    return dict(layout=list(layout.values()), entry=entry, launcher=launch, available=selected is not None,
                selected_route=selected, known_dlls_checked=windows)


def print_report(report):
    for title, checks in [('Layout (information only)', report['layout']),
                          ('Entry route (bin/win64/winmm.dll)', report['entry']['checks']),
                          ('Launcher route (bin/win64/wsock32.dll)', report['launcher']['checks'])]:
        print(title)
        for row in checks:
            status = 'ok' if row['ok'] else 'warning' if row.get('advisory') else 'not ok'
            print(f'  {status:7} {row["check"]}  {row["evidence"]}')
    for name in ('entry', 'launcher'):
        result = report[name]
        verdict = 'available' if result['available'] else 'not available'
        print(f'{name} route: {verdict} ({result["reason"]})')
    chosen = report['selected_route']
    print(f'overall: available (selected {chosen} route)' if chosen else 'overall: not available (neither route)')


class Arguments(argparse.ArgumentParser):
    def error(self, message):
        raise ValueError(message)  # also give --json callers one object on a usage error


def main(argv=None):
    argv = sys.argv[1:] if argv is None else argv
    parser = Arguments(description=__doc__)
    parser.add_argument('--game', type=Path, required=True, help="the Garry's Mod root to read")
    parser.add_argument('--json', action='store_true', help='print one JSON object')
    parser.add_argument('--windows', action='store_true', help='also read the native Windows KnownDLLs registry key')
    try:
        args = parser.parse_args(argv)
        report = audit(args.game, args.windows)
    except (OSError, ValueError) as error:
        if '--json' in argv:
            print(json.dumps({'error': str(error)}))
        else:
            print(f'loader_route_audit: {error}', file=sys.stderr)
        return 2
    if args.json:
        print(json.dumps(report, indent=2))
    else:
        print_report(report)
    return 0 if report['available'] else 1


if __name__ == '__main__':
    sys.exit(main())
