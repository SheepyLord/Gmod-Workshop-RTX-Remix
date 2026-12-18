"""Native files that Windows 10 cannot load: imports of functions only Windows 11 has (ADR 0423).

A DLL or EXE that imports a function its system DLL does not export does not load at all: Windows refuses it with
error 127, and so does every module that links it. RTX IO 0.6.39557084's rtxio.dll imports Windows 11's I/O ring
functions, the runtime's d3d9.dll links rtxio.dll, and on Windows 10 every RTX start fell back to a start without RTX
(ADR 0423). This module reads a PE file's import tables (static and delay-load) and names the imports of functions
Microsoft documents for Windows 11 only (build 22000 or later). package_workshop.py refuses a package with a static one;
a delay-load one is reported, since it fails only when called.

  python tools/windows_imports.py <file or folder> [...] [--json]

Exit codes: 0 no static import of a Windows 11-only function; 1 at least one; 2 usage."""
from __future__ import annotations

import argparse
import json
import mmap
import struct
import sys
from pathlib import Path

# Functions Microsoft documents with "Minimum supported client: Windows Build 22000" (Windows 11) and Windows 10 does
# not export, by the system DLLs that hold them. Extend it from Microsoft's documentation, never from a guess.
WINDOWS11_ONLY = frozenset({
    # ioringapi.h, the I/O ring API.
    'BuildIoRingCancelRequest', 'BuildIoRingFlushFile', 'BuildIoRingReadFile', 'BuildIoRingRegisterBuffers',
    'BuildIoRingRegisterFileHandles', 'BuildIoRingWriteFile', 'CloseIoRing', 'CreateIoRing', 'GetIoRingInfo',
    'IsIoRingOpSupported', 'PopIoRingCompletion', 'QueryIoRingCapabilities', 'SetIoRingCompletionEvent', 'SubmitIoRing',
    # ntdll's I/O ring system calls behind it.
    'NtCreateIoRing', 'NtQueryIoRingCapabilities', 'NtSetInformationIoRing', 'NtSubmitIoRing',
    # processthreadsapi.h, CPU set masks across processor groups.
    'GetProcessDefaultCpuSetMasks', 'GetThreadSelectedCpuSetMasks', 'SetProcessDefaultCpuSetMasks',
    'SetThreadSelectedCpuSetMasks',
    # processthreadsapi.h, machine type support.
    'GetMachineTypeAttributes',
})
SYSTEM_DLLS = ('kernel32.dll', 'kernelbase.dll', 'ntdll.dll')
NATIVE_SUFFIXES = ('.dll', '.exe')


class _Image:
    def __init__(self, data):
        self.d = data
        if len(data) < 0x40 or data[:2] != b'MZ':
            raise ValueError('not a PE file')
        pe = struct.unpack_from('<I', data, 0x3C)[0]
        if pe + 24 > len(data) or data[pe:pe + 4] != b'PE\0\0':
            raise ValueError('not a PE file')
        sections, optional_size = struct.unpack_from('<H', data, pe + 6)[0], struct.unpack_from('<H', data, pe + 20)[0]
        optional = pe + 24
        magic = struct.unpack_from('<H', data, optional)[0]
        if magic not in (0x10B, 0x20B):
            raise ValueError('unknown optional header')
        self.pe64 = magic == 0x20B
        directories = optional + (112 if self.pe64 else 96)
        count = struct.unpack_from('<I', data, directories - 4)[0]
        self.directories = [struct.unpack_from('<II', data, directories + 8 * i) if i < count else (0, 0)
                            for i in range(16)]
        table = optional + optional_size
        self.sections = []
        for i in range(sections):
            virtual_size, address, raw_size, raw = struct.unpack_from('<IIII', data, table + 40 * i + 8)
            self.sections.append((address, max(virtual_size, raw_size), raw, raw_size))

    def offset(self, rva: int) -> int:
        for address, size, raw, raw_size in self.sections:
            if address <= rva < address + size and rva - address < raw_size:
                return raw + rva - address
        raise ValueError(f'address {rva:#x} is in no section')

    def text(self, rva: int) -> str:
        start = self.offset(rva)
        end = self.d.find(b'\0', start, start + 4096)
        if end < 0:
            raise ValueError('unterminated name')
        return bytes(self.d[start:end]).decode('latin-1')

    def names(self, rva: int) -> list[str]:
        size, form, flag = (8, '<Q', 1 << 63) if self.pe64 else (4, '<I', 1 << 31)
        at, found = self.offset(rva), []
        while len(found) < 65536:
            value = struct.unpack_from(form, self.d, at)[0]
            if not value:
                break
            found.append(f'#{value & 0xFFFF}' if value & flag else self.text((value & 0x7FFFFFFF) + 2))
            at += size
        return found

    def imports(self) -> list[tuple[str, str, str]]:
        found = []
        rva = self.directories[1][0]
        if rva:
            at = self.offset(rva)
            while True:
                lookup, _, _, name, thunks = struct.unpack_from('<IIIII', self.d, at)
                if not (lookup or name or thunks):
                    break
                found += [(self.text(name).lower(), f, 'static') for f in self.names(lookup or thunks)]
                at += 20
        rva = self.directories[13][0]
        if rva:
            at = self.offset(rva)
            while True:
                _, name, _, _, lookup = struct.unpack_from('<IIIII', self.d, at)
                if not name:
                    break
                found += [(self.text(name).lower(), f, 'delay') for f in self.names(lookup)]
                at += 32
        return found


def imports(data) -> list[tuple[str, str, str]]:
    """(dll, function, "static" or "delay") for each import of a PE image given as bytes or a buffer.
    Raises ValueError for data that is not a readable PE image."""
    try:
        return _Image(data).imports()
    except (struct.error, IndexError) as error:
        raise ValueError(f'unreadable PE image: {error}') from None


def windows11_only(found: list[tuple[str, str, str]]) -> list[tuple[str, str, str]]:
    """The imports among `found` that Windows 10 does not have."""
    return [(dll, name, kind) for dll, name, kind in found
            if (dll in SYSTEM_DLLS or dll.startswith('api-ms-win-')) and (name in WINDOWS11_ONLY or 'ioring' in dll)]


def check_file(path: Path) -> list[tuple[str, str, str]] | None:
    """The Windows 11-only imports of one file, or None when it is not a readable PE image."""
    try:
        with open(path, 'rb') as f:
            if f.read(2) != b'MZ':
                return None
            with mmap.mmap(f.fileno(), 0, access=mmap.ACCESS_READ) as view:
                return windows11_only(imports(view))
    except (OSError, ValueError):
        return None


def scan(paths) -> dict[str, list[tuple[str, str, str]]]:
    """Each .dll and .exe file under the given files and folders that imports a Windows 11-only function, by path."""
    findings = {}
    for top in map(Path, paths):
        files = [top] if top.is_file() else sorted(p for p in top.rglob('*') if p.is_file())
        for path in files:
            if path.suffix.lower() in NATIVE_SUFFIXES:
                found = check_file(path)
                if found:
                    findings[str(path)] = found
    return findings


def describe(findings: dict, base: Path | None = None) -> list[str]:
    """One line per file: its path (relative to `base` when given) and its Windows 11-only imports."""
    lines = []
    for path, found in findings.items():
        shown = Path(path).relative_to(base).as_posix() if base else path
        lines.append(f'{shown}: ' + ', '.join(f'{dll}!{name}{" (delay-load)" if kind == "delay" else ""}'
                                              for dll, name, kind in found))
    return lines


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument('paths', nargs='+', type=Path, help='files or folders to check')
    parser.add_argument('--json', action='store_true', help='print the findings as JSON')
    args = parser.parse_args(argv)
    missing = [str(p) for p in args.paths if not p.exists()]
    if missing:
        print('windows_imports: no such file or folder: ' + ', '.join(missing), file=sys.stderr)
        return 2
    findings = scan(args.paths)
    if args.json:
        print(json.dumps({path: [list(f) for f in found] for path, found in findings.items()}, indent=1))
    else:
        for line in describe(findings):
            print(line)
        print(f'{len(findings)} file(s) import a function Windows 10 does not have')
    return 1 if any(kind == 'static' for found in findings.values() for _, _, kind in found) else 0


if __name__ == '__main__':
    sys.exit(main())
