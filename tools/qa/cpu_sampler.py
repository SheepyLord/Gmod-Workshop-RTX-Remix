"""Cycle-weighted CPU sampling for a native x64 Windows process. See cpu_sampler.py.md."""
from __future__ import annotations

import argparse
from array import array
from bisect import bisect_right
from collections import defaultdict
from collections.abc import Mapping
from contextlib import ExitStack
import ctypes as ct
from functools import lru_cache
from itertools import groupby
import json
import math
import os
from pathlib import Path
import re
from statistics import median
import struct
import sys
import threading
import time
import uuid


DWORD, QWORD, PTR = ct.c_uint32, ct.c_uint64, ct.c_void_p
DWORD_P, QWORD_P = ct.POINTER(DWORD), ct.POINTER(QWORD)
INVALID = 0xffffffff
PROCESS_RIGHTS = 0x0400 | 0x0010  # QUERY_INFORMATION | VM_READ
THREAD_RIGHTS = 0x0002 | 0x0008 | 0x0040  # SUSPEND_RESUME | GET_CONTEXT | QUERY_INFORMATION


class ThreadEntry(ct.Structure):
    _fields_ = [(k, DWORD) for k in ("size", "usage", "tid", "pid", "priority", "delta", "flags")]


class ModuleInfo(ct.Structure):
    _fields_ = [("base", PTR), ("size", DWORD), ("entry", PTR)]


class MemoryInfo(ct.Structure):
    _fields_ = [("base", PTR), ("allocation", PTR), ("initial_protect", DWORD),
                ("partition", ct.c_ushort), ("size", ct.c_size_t), ("state", DWORD),
                ("protect", DWORD), ("type", DWORD)]


class Context(ct.Structure):
    # AMD64 CONTEXT in winnt.h. Windows requires 16-byte alignment even for this subset.
    _fields_ = [("home", QWORD * 6), ("flags", DWORD), ("mxcsr", DWORD),
                ("segments", ct.c_ushort * 6), ("eflags", DWORD), ("debug", QWORD * 6),
                ("rax_to_rbx", QWORD * 4), ("rsp", QWORD), ("rbp_to_r15", QWORD * 11),
                ("rip", QWORD), ("extended", ct.c_ubyte * 976)]


def bind(dll, name, result, *arguments):
    fn = getattr(dll, name)
    fn.argtypes, fn.restype = arguments, result
    return fn


if os.name == "nt":
    # LOAD_LIBRARY_SEARCH_SYSTEM32 also applies to DbgHelp below.
    kernel = ct.WinDLL("kernel32", winmode=0x800, use_last_error=True)
    psapi = ct.WinDLL("psapi", winmode=0x800, use_last_error=True)
    user = ct.WinDLL("user32", winmode=0x800, use_last_error=True)
    window_proc = ct.WINFUNCTYPE(ct.c_int, PTR, ct.c_ssize_t)
    bind(kernel, "OpenProcess", PTR, DWORD, ct.c_int, DWORD)
    bind(kernel, "OpenThread", PTR, DWORD, ct.c_int, DWORD)
    bind(kernel, "CloseHandle", ct.c_int, PTR)
    bind(kernel, "IsWow64Process2", ct.c_int, PTR, ct.POINTER(ct.c_ushort), ct.POINTER(ct.c_ushort))
    bind(kernel, "CreateToolhelp32Snapshot", PTR, DWORD, DWORD)
    bind(kernel, "Thread32First", ct.c_int, PTR, ct.POINTER(ThreadEntry))
    bind(kernel, "Thread32Next", ct.c_int, PTR, ct.POINTER(ThreadEntry))
    bind(kernel, "GetProcessIdOfThread", DWORD, PTR)
    bind(kernel, "GetThreadDescription", ct.c_long, PTR, ct.POINTER(PTR))
    bind(kernel, "LocalFree", PTR, PTR)
    bind(kernel, "GetThreadTimes", ct.c_int, PTR, QWORD_P, QWORD_P, QWORD_P, QWORD_P)
    bind(kernel, "QueryThreadCycleTime", ct.c_int, PTR, QWORD_P)
    bind(kernel, "SuspendThread", DWORD, PTR)
    bind(kernel, "ResumeThread", DWORD, PTR)
    bind(kernel, "GetThreadContext", ct.c_int, PTR, ct.POINTER(Context))
    bind(kernel, "ReadProcessMemory", ct.c_int, PTR, PTR, PTR, ct.c_size_t, ct.POINTER(ct.c_size_t))
    bind(kernel, "VirtualQueryEx", ct.c_size_t, PTR, PTR, ct.POINTER(MemoryInfo), ct.c_size_t)
    bind(kernel, "CreateEventW", PTR, PTR, ct.c_int, ct.c_int, ct.c_wchar_p)
    bind(kernel, "SetEvent", ct.c_int, PTR)
    bind(kernel, "CreateWaitableTimerExW", PTR, PTR, ct.c_wchar_p, DWORD, DWORD)
    bind(kernel, "SetWaitableTimer", ct.c_int, PTR, ct.POINTER(ct.c_int64), ct.c_long, PTR, PTR, ct.c_int)
    bind(kernel, "WaitForMultipleObjects", DWORD, DWORD, ct.POINTER(PTR), ct.c_int, DWORD)
    bind(psapi, "EnumProcessModulesEx", ct.c_int, PTR, ct.POINTER(PTR), DWORD, DWORD_P, DWORD)
    bind(psapi, "GetModuleFileNameExW", DWORD, PTR, PTR, ct.c_wchar_p, DWORD)
    bind(psapi, "GetModuleInformation", ct.c_int, PTR, PTR, ct.POINTER(ModuleInfo), DWORD)
    bind(user, "EnumWindows", ct.c_int, window_proc, ct.c_ssize_t)
    bind(user, "GetClassNameW", ct.c_int, PTR, ct.c_wchar_p, ct.c_int)
    bind(user, "GetWindowThreadProcessId", DWORD, PTR, DWORD_P)


def win_error():
    return ct.WinError(ct.get_last_error())


def needed(result):
    if not result:
        raise win_error()
    return result


def own_handle(resources, handle):
    needed(handle)
    resources.callback(kernel.CloseHandle, handle)
    return handle


def check_architecture(process):
    target, native = ct.c_ushort(), ct.c_ushort()
    needed(kernel.IsWow64Process2(process, ct.byref(target), ct.byref(native)))
    if (target.value or native.value) != 0x8664:
        raise ValueError("the sampler requires an x64 interpreter and an x64 target")


def thread_ids(pid):
    snapshot = kernel.CreateToolhelp32Snapshot(4, 0)  # TH32CS_SNAPTHREAD
    if snapshot == PTR(-1).value:
        raise win_error()
    try:
        entry = ThreadEntry(size=ct.sizeof(ThreadEntry))
        more = kernel.Thread32First(snapshot, ct.byref(entry))
        ids = []
        while more:
            if entry.pid == pid:
                ids.append(entry.tid)
            more = kernel.Thread32Next(snapshot, ct.byref(entry))
        if ct.get_last_error() != 18:  # ERROR_NO_MORE_FILES
            raise win_error()
        return ids
    finally:
        kernel.CloseHandle(snapshot)


def thread_name(handle):
    text = PTR()
    if kernel.GetThreadDescription(handle, ct.byref(text)) < 0 or not text:
        return ""
    try:
        return ct.wstring_at(text)
    finally:
        kernel.LocalFree(text)


def thread_times(handle):
    created, exited, system, user_time = (QWORD() for _ in range(4))
    needed(kernel.GetThreadTimes(handle, ct.byref(created), ct.byref(exited), ct.byref(system), ct.byref(user_time)))
    return created.value, exited.value, system.value, user_time.value


def cycles(handle):
    value = QWORD()
    needed(kernel.QueryThreadCycleTime(handle, ct.byref(value)))
    return value.value


def window_thread(pid):
    tids = []
    @window_proc
    def visit(hwnd, _):
        owner = DWORD()
        tid = user.GetWindowThreadProcessId(hwnd, ct.byref(owner))
        if owner.value == pid:
            name = ct.create_unicode_buffer(256)
            if user.GetClassNameW(hwnd, name, len(name)) and name.value == "Valve001":
                tids.append(tid)
                return 0
        return 1
    user.EnumWindows(visit, 0)
    return tids[0] if tids else None


INFRA = re.compile(r"^(?:(?:ntdll|kernel32|kernelbase|win32u|user32|ucrtbase|vcruntime140.*|msvcp140.*)"
                   r"\.dll|anonymous|unknown)$", re.I)
RUNTIME = (r"(?:d3d9|_?nvngx.*|nvsdk_ngx.*|sl\..*|streamline.*|nrd|nrc[_-].*|usd.*|remixcategories|"
           r"remixparticlesystem|rtxio|tbb(?:malloc)?\d*|libxess|amd_fidelityfx_vk|gfsdk_aftermath.*|"
           r"nvlowlatencyvk|cudart64_.*|nvrtc.*)\.dll")
GAME = (r"(?:engine|client|server|vphysics|studiorender|materialsystem|shaderapidx9|datacache|vstdlib|tier0|"
        r"filesystem_stdio|vgui2|vguimatsurface|launcher|inputsystem|scenefilecache|soundemittersystem)\.dll")


class Groups:
    def __init__(self, overrides, exe):
        self.custom = []
        for item in overrides:
            name, sep, pattern = item.partition("=")
            if not sep or not name or not pattern:
                raise ValueError("group must be NAME=REGEX")
            self.custom.append((name, re.compile(pattern, re.I)))
        windows = Path(os.environ["SystemRoot"]).as_posix().rstrip("/")
        game_bins = []
        if exe.name.lower() in ("gmod.exe", "hl2.exe"):
            root = next((p.parent for p in exe.parents if p.name.lower() == "bin"), exe.parent)
            game_bins = [(root / sub).as_posix() for sub in ("bin", "garrysmod/bin")]
        self.rules = [
            ("lua", r"^(?:lua_shared\.dll|anonymous-exec)$"),
            ("runtime", rf"^{RUNTIME}$|/native-loader/packages/[^/]+/[^/]+/runtime/|/nvidia/ngx/models/"),
            ("gpu-driver", r"^nv.*\.dll$|/driverstore/filerepository/nv[^/]*/"),
            ("native-addons", r"^(?:gmcl_|gmsv_|mmdhl_).*\.dll$|/garrysmod/lua/bin/|/bin/win64/winmm\.dll$"),
            ("game", rf"^{GAME}$|^(?:gmod|hl2)\.exe$" + "".join("|^" + re.escape(p) + "/" for p in game_bins)),
            ("os", "^" + re.escape(windows) + "/"),
        ]
        replaced = {name for name, _ in self.custom}
        self.rules = self.custom + [(name, re.compile(pattern, re.I)) for name, pattern in self.rules
                                    if name not in replaced]

    def classify(self, name, path=""):
        if name in ("no-owner", "unobserved"):
            return name
        location = str(path).replace("\\", "/")
        return next((group for group, regex in self.rules if regex.search(name) or regex.search(location)), "other")


def remote_bytes(process, address, size):
    if size <= 0:
        return b""
    buf = (ct.c_char * size)()
    count = ct.c_size_t()
    kernel.ReadProcessMemory(process, address, buf, size, ct.byref(count))
    return buf.raw[:count.value]


def pdb_id(guid, age):
    return {"guid": str(uuid.UUID(bytes_le=bytes(guid))), "age": age}


class Image:
    """Only PE metadata up front. Code pages used to validate calls are read on demand."""
    def __init__(self, process, base, size, path):
        self.process, self.base, self.size, self.path = process, base, size, path
        self.name = Path(path).name
        self.sections = []
        self.section_headers = self.size_of_code = None
        self.pdb = None
        self.pdb_name = ""
        self.export_rva = 0
        self.export_data = b""
        self.header_error = None
        try:
            self.read_headers()
        except (ValueError, struct.error) as exc:
            self.header_error = str(exc)

    def read(self, rva, size):
        if rva < 0 or size < 0 or rva + size > self.size:
            return b""
        return remote_bytes(self.process, self.base + rva, size)

    def read_headers(self):
        dos = self.read(0, 64)
        if dos[:2] != b"MZ":
            raise ValueError("unreadable DOS header")
        pe, = struct.unpack_from("<I", dos, 60)
        coff = self.read(pe, 24)
        if coff[:4] != b"PE\0\0":
            raise ValueError("unreadable PE header")
        count, = struct.unpack_from("<H", coff, 6)
        optional_size, = struct.unpack_from("<H", coff, 20)
        optional = self.read(pe + 24, optional_size)
        if optional[:2] != b"\x0b\x02" or count > 96:
            raise ValueError("invalid PE32+ headers")
        sections = self.read(pe + 24 + optional_size, count * 40)
        if count and len(sections) == count * 40:
            self.section_headers = sections
            self.size_of_code, = struct.unpack_from("<I", optional, 4)
        for i in range(count):
            vsize, rva, raw_size = struct.unpack_from("<III", sections, 40 * i + 8)
            flags, = struct.unpack_from("<I", sections, 40 * i + 36)
            if flags & 0x20000000:  # IMAGE_SCN_MEM_EXECUTE
                self.sections.append((rva, min(self.size, rva + max(vsize, raw_size))))
        directories, = struct.unpack_from("<I", optional, 108)
        if directories:
            self.export_rva, size = struct.unpack_from("<II", optional, 112)
            if self.export_rva and size <= 32 * 1024**2:
                self.export_data = self.read(self.export_rva, size)
        if directories > 6:
            rva, size = struct.unpack_from("<II", optional, 112 + 6 * 8)
            debug = self.read(rva, min(size, 28 * 256))
            for i in range(0, len(debug) - 27, 28):
                kind, length, address = struct.unpack_from("<III", debug, i + 12)
                if kind == 2:  # IMAGE_DEBUG_TYPE_CODEVIEW
                    record = self.read(address, min(length, 4096))
                    if record.startswith(b"RSDS") and len(record) >= 24:
                        self.pdb = pdb_id(record[4:20], struct.unpack_from("<I", record, 20)[0])
                        self.pdb_name = Path(os.fsdecode(record[24:].split(b"\0", 1)[0])).name
                        break

    def exports(self):
        """Named and ordinal-only executable exports, excluding forwarded exports."""
        data, base = self.export_data, self.export_rva
        if len(data) < 40:
            return []
        ordinal_base, nfunc, nnames, funcs, names, ordinals = struct.unpack_from("<6I", data, 16)
        def table(rva, count, code):
            start = rva - base
            length = count * struct.calcsize("<" + code)
            if count and (start < 0 or start + length > len(data)):
                raise ValueError("export table outside directory")
            return [v for v, in struct.iter_unpack("<" + code, memoryview(data)[start:start + length])]
        try:
            addresses = table(funcs, nfunc, "I")
            by_ordinal = {}
            for ordinal, rva in zip(table(ordinals, nnames, "H"), table(names, nnames, "I")):
                offset = rva - base
                if 0 <= offset < len(data):
                    end = data.find(b"\0", offset, offset + 4096)
                    if end >= 0:
                        by_ordinal[ordinal] = data[offset:end].decode("ascii", "replace")
        except ValueError:
            return []
        return sorted((self.base + rva, by_ordinal.get(i, f"ordinal #{ordinal_base + i}"))
                      for i, rva in enumerate(addresses) if rva and not base <= rva < base + len(data)
                      and any(lo <= rva < hi for lo, hi in self.sections))


def call_ends_at(code, end):
    if end >= 5 and code[end - 5] == 0xe8:
        return True
    # FF /2: ModRM chooses a register or memory, optionally SIB and disp8/disp32.
    # REX prefixes do not change the length of the suffix checked here.
    for length in (2, 3, 4, 6, 7):
        i = end - length
        if i < 0 or code[i] != 0xff:
            continue
        modrm = code[i + 1]
        if modrm & 0x38 != 0x10:
            continue
        mod, rm = modrm >> 6, modrm & 7
        sib = mod != 3 and rm == 4
        if sib and length < 3:
            continue
        base = code[i + 2] & 7 if sib else rm
        disp = 4 if mod == 2 or (mod == 0 and base == 5) else int(mod == 1)
        if length == 2 + int(sib) + disp:
            return True
    return False


class Modules:
    def __init__(self, process, overrides):
        self.process = process
        self.active = {}
        self.history = []
        self.bases = []
        self.next_refresh = 0
        self.missing_image = {}
        self.unknown_stack_word = False
        self.caller = lru_cache(65536)(self._caller)
        self.code_page = lru_cache(8192)(self._code_page)
        self.refresh()
        self.groups = Groups(overrides, Path(self.exe))

    def refresh(self):
        self.next_refresh = time.monotonic() + .25
        slots, used = (PTR * 256)(), DWORD()
        while True:
            needed(psapi.EnumProcessModulesEx(self.process, slots, ct.sizeof(slots), ct.byref(used), 3))
            if used.value <= ct.sizeof(slots):
                break
            slots = (PTR * (used.value // ct.sizeof(PTR) + 32))()
        bases = slots[:used.value // ct.sizeof(PTR)]
        current = {}
        for base in bases:
            image = self.active.get(base)
            if image is None:
                info, path = ModuleInfo(), ct.create_unicode_buffer(32768)
                if (not psapi.GetModuleInformation(self.process, base, ct.byref(info), ct.sizeof(info))
                        or not psapi.GetModuleFileNameExW(self.process, base, path, len(path))):
                    continue  # unloaded since enumeration
                image = Image(self.process, base, info.size, path.value)
                self.history.append(image)
            current[base] = image
        if current != self.active:
            self.caller.cache_clear()
            self.active, self.bases = current, sorted(current)
        if not hasattr(self, "exe"):
            if not current:
                raise ValueError("process has no readable images")
            self.exe = next(iter(current.values())).path

    def find(self, address):
        i = bisect_right(self.bases, address) - 1
        if i >= 0:
            image = self.active[self.bases[i]]
            if address < image.base + image.size:
                return image
        return None

    def unknown_refresh(self):
        if time.monotonic() >= self.next_refresh:
            try:
                self.refresh()
            except OSError:
                pass  # process exiting

    def locate(self, address):
        image = self.find(address)
        if image:
            return image
        info = MemoryInfo()
        if not kernel.VirtualQueryEx(self.process, address, ct.byref(info), ct.sizeof(info)):
            return "unknown"
        # A previously unseen mapped image can appear between two samples. Refresh
        # immediately for it, without enumerating modules for every JIT instruction.
        if info.type == 0x1000000 and time.monotonic() >= self.missing_image.get(info.allocation, 0):
            self.next_refresh = 0
            self.missing_image[info.allocation] = time.monotonic() + .25
        self.unknown_refresh()
        image = self.find(address)
        if image:
            return image
        if info.state == 0x1000 and info.protect & 0xf0:  # MEM_COMMIT, PAGE_EXECUTE*
            return "anonymous-exec" if info.type == 0x20000 else "mapped-exec"
        return "anonymous"

    def _code_page(self, image, page, lo, hi):
        # Include the previous seven bytes for calls ending at a page boundary.
        start = max(lo, page - 7)
        return start, image.read(start, min(hi, page + 4096) - start)

    def _caller(self, address):
        image = self.find(address)
        if not image:
            self.unknown_stack_word = True
            return None
        rva = address - image.base
        for lo, hi in image.sections:
            if lo <= rva < hi:
                start, data = self.code_page(image, rva & ~4095, lo, hi)
                end = rva - start
                if end <= len(data) and call_ends_at(data, end):
                    return image
        return None

    def callers(self, words):
        if self.unknown_stack_word and time.monotonic() >= self.next_refresh:
            self.unknown_stack_word = False
            self.unknown_refresh()
        found = []
        for address in words:
            if 0x10000 <= address < 1 << 47:
                image = self.caller(address)
                if image:
                    found.append((image, address - 1))
                    if len(found) == 12:
                        break
        return found


# DbgHelp's public ABI (dbghelp.h). Use its own PDB reader for file identity, including large MSF files.
class FileIndex(ct.Structure):
    _fields_ = [("size", DWORD), ("file", ct.c_wchar * 261), ("stripped", DWORD), ("timestamp", DWORD),
                ("image_size", DWORD), ("dbg", ct.c_wchar * 261), ("pdb", ct.c_wchar * 261),
                ("guid", ct.c_ubyte * 16), ("signature", DWORD), ("age", DWORD)]


class SymbolModule(ct.Structure):
    _fields_ = [("size", DWORD), ("base", QWORD), ("image_size", DWORD), ("timestamp", DWORD),
                ("checksum", DWORD), ("symbols", DWORD), ("kind", DWORD), ("module_name", ct.c_wchar * 32),
                ("image_name", ct.c_wchar * 256), ("loaded_image", ct.c_wchar * 256),
                ("loaded_pdb", ct.c_wchar * 256), ("cv_sig", DWORD), ("cv_data", ct.c_wchar * 780),
                ("pdb_sig", DWORD), ("guid", ct.c_ubyte * 16), ("age", DWORD), ("unmatched", DWORD),
                ("other_flags", DWORD * 8)]


class SymbolInfo(ct.Structure):
    _fields_ = [("size", DWORD), ("type_index", DWORD), ("reserved", QWORD * 2), ("index", DWORD),
                ("sym_size", DWORD), ("module", QWORD), ("flags", DWORD), ("value", QWORD), ("address", QWORD),
                ("register", DWORD), ("scope", DWORD), ("tag", DWORD), ("length", DWORD), ("capacity", DWORD),
                ("name", ct.c_wchar * 1)]


DBG_LOCK = threading.Lock()  # DbgHelp is single-threaded, including its process-wide options.


def symbol_overrides(specs):
    """Case-insensitive image basename -> one explicitly chosen local PDB."""
    result = {}
    if isinstance(specs, Mapping):
        pairs = specs.items()
    else:
        pairs = []
        items = (specs,) if isinstance(specs, str) else specs
        for item in items:
            module, _, path = item.partition("=")
            pairs.append((module, path))
    for module, filename in pairs:
        if not module or Path(module).name != module or not filename:
            raise ValueError("--symbols-for requires MODULE=PDB with the image's filename")
        path = Path(filename).resolve(strict=True)
        if not path.is_file() or path.suffix.lower() != ".pdb":
            raise ValueError(f"--symbols-for needs a PDB file for {module}")
        key = module.casefold()
        if key in result and result[key] != path:
            raise ValueError(f"conflicting PDB overrides for {module}")
        result[key] = path
    return result


MSF7 = b"Microsoft C/C++ MSF 7.00\r\n\x1aDS\0\0\0"


def msf_container(path):
    """Whether the file has an MSF 7 container's header and every block it declares. DbgHelp is asked for a
    file's identity only then: Windows Server 2022's DbgHelp faults (an access violation) on a file that is no
    PDB, where Windows 11's answers that it cannot read it."""
    try:
        with Path(path).open("rb") as f:
            header = f.read(56)
            if len(header) < 56 or not header.startswith(MSF7):
                return False
            block, _, blocks = struct.unpack_from("<3I", header, 32)
            return (block in (512, 1024, 2048, 4096, 8192, 16384, 32768, 65536) and blocks > 0
                    and blocks * block <= os.fstat(f.fileno()).st_size)
    except OSError:
        return False


def pdb_section_headers(path):
    """Read the linker's final PE section headers in MSF 7 DBI, or None if omitted."""
    with path.open("rb") as f:
        header = f.read(56)
        if not header.startswith(MSF7):
            return None
        block, _, blocks, directory_size, _, block_map = struct.unpack_from("<6I", header, 32)
        if block not in (512, 1024, 2048, 4096, 8192, 16384, 32768, 65536):
            return None
        if blocks * block > os.fstat(f.fileno()).st_size:
            raise ValueError("invalid MSF block geometry")

        def block_count(size):
            return (size + block - 1) // block

        def read_block(index, start, size):
            if index >= blocks or start + size > block:
                raise ValueError("PDB block outside file")
            f.seek(index * block + start)
            data = f.read(size)
            if len(data) != size:
                raise ValueError("short PDB block")
            return data

        def read_pages(page_ids, start, size):
            data = bytearray()
            while len(data) < size:
                page, offset = divmod(start + len(data), block)
                page_id, = struct.unpack_from("<I", page_ids, page * 4)
                data.extend(read_block(page_id, offset, min(size - len(data), block - offset)))
            return data

        directory_pages = read_block(block_map, 0, block_count(directory_size) * 4)
        def directory(start, size):
            if start + size > directory_size:
                raise ValueError("incomplete PDB stream directory")
            return read_pages(directory_pages, start, size)

        num_streams, = struct.unpack("<I", directory(0, 4))
        def stream_size(index):
            if index >= num_streams:
                raise ValueError("invalid PDB stream index")
            return struct.unpack("<I", directory(4 * (1 + index), 4))[0]

        def read_stream(index, start, size):
            length = stream_size(index)
            if length == INVALID or start + size > length:
                raise ValueError("range outside PDB stream")
            sizes = struct.iter_unpack("<I", directory(4, 4 * index))
            preceding = sum(block_count(n) for n, in sizes if n != INVALID)
            page, offset = divmod(start, block)
            table = 4 * (1 + num_streams + preceding + page)
            return read_pages(directory(table, 4 * block_count(offset + size)), offset, size)

        if num_streams <= 3 or stream_size(3) in (0, INVALID):
            return None
        dbi = read_stream(3, 0, 64)
        if dbi[:4] != b"\xff\xff\xff\xff":
            return None
        # DBI's optional debug header follows the five variable-sized substreams
        # at offsets 24..40 and the edit-and-continue substream. Entry 5 is SectionHdr.
        optional_size, edit_size = struct.unpack_from("<II", dbi, 48)
        if optional_size < 12:
            return None
        start = 64 + sum(struct.unpack_from("<5I", dbi, 24)) + edit_size
        section_stream, = struct.unpack("<H", read_stream(3, start + 10, 2))
        if section_stream == 0xffff:
            return None
        length = stream_size(section_stream)
        if not 0 < length <= 96 * 40 or length % 40:
            raise ValueError("invalid PDB section table")
        return read_stream(section_stream, 0, length)


def check_pdb_layout(image, path):
    if image.section_headers is None:
        return {"status": "unavailable", "reason": "live PE section headers unavailable"}
    try:
        headers = pdb_section_headers(path)
    except (OSError, ValueError, struct.error) as exc:
        return {"status": "invalid", "reason": str(exc)}
    if headers is None:
        return {"status": "unavailable", "reason": "PDB has no readable final section table"}
    # IMAGE_SECTION_HEADER: Name, VirtualSize, SizeOfRawData, Characteristics.
    def names_and_sizes(data):
        return [(name.split(b"\0", 1)[0], size) for name, size in struct.iter_unpack("<8sI28x", data)]
    code_size = sum(raw for raw, flags in struct.iter_unpack("<16xI16xI", headers) if flags & 0x20)
    same_sections = names_and_sizes(headers) == names_and_sizes(image.section_headers)
    ok = same_sections and code_size == image.size_of_code
    return {"status": "match" if ok else "mismatch", "section_names_and_sizes_match": same_sections,
            "image_code_bytes": image.size_of_code, "pdb_code_bytes": code_size}


class Symbols:
    def __init__(self, paths, overrides=None):
        self.paths = paths
        self.overrides = overrides or {}
        dbg = ct.WinDLL("dbghelp", winmode=0x800, use_last_error=True)
        self.dbg, self.session = dbg, id(self)
        bind(dbg, "SymInitializeW", ct.c_int, PTR, ct.c_wchar_p, ct.c_int)
        bind(dbg, "SymCleanup", ct.c_int, PTR)
        bind(dbg, "SymGetOptions", DWORD)
        bind(dbg, "SymSetOptions", DWORD, DWORD)
        bind(dbg, "SymSetSearchPathW", ct.c_int, PTR, ct.c_wchar_p)
        bind(dbg, "SymLoadModuleExW", QWORD, PTR, PTR, ct.c_wchar_p, ct.c_wchar_p, QWORD, DWORD, PTR, DWORD)
        bind(dbg, "SymUnloadModule64", ct.c_int, PTR, QWORD)
        bind(dbg, "SymFromAddrW", ct.c_int, PTR, QWORD, QWORD_P, ct.POINTER(SymbolInfo))
        bind(dbg, "SymGetModuleInfoW64", ct.c_int, PTR, QWORD, ct.POINTER(SymbolModule))
        bind(dbg, "SymSrvGetFileIndexInfoW", ct.c_int, ct.c_wchar_p, ct.POINTER(FileIndex), DWORD)
        bind(dbg, "UnDecorateSymbolNameW", DWORD, ct.c_wchar_p, ct.c_wchar_p, DWORD, DWORD)
        self.identities = {}

    def file_id(self, path):
        if path not in self.identities:
            index = FileIndex(size=ct.sizeof(FileIndex))
            ok = msf_container(path) and self.dbg.SymSrvGetFileIndexInfoW(str(path), ct.byref(index), 0)
            self.identities[path] = pdb_id(index.guid, index.age) if ok else None
        return self.identities[path]

    def candidates(self, image):
        names = {Path(image.name).with_suffix(".pdb").name.lower()}
        if image.pdb_name:
            names.add(image.pdb_name.lower())
        candidates = []
        for path in self.paths:
            if path.is_dir():
                candidates.extend(p for n in sorted(names) if (p := path / n).is_file())
            elif path.name.lower() in names or (image.pdb and self.file_id(path) == image.pdb):
                candidates.append(path)
        if not candidates:
            directory = Path(image.path).parent
            candidates.extend(p for n in sorted(names) if (p := directory / n).is_file())
        return dict.fromkeys(candidates)

    def undecorate(self, name):
        if name.startswith("?"):
            buf = ct.create_unicode_buffer(4096)
            if self.dbg.UnDecorateSymbolNameW(name, buf, len(buf), 0):
                return buf.value
        return name

    def loaded_pdb(self, base, image, expected, direct_path):
        info = SymbolModule(size=ct.sizeof(SymbolModule))
        if (base != image.base or not self.dbg.SymGetModuleInfoW64(self.session, base, ct.byref(info))
                or info.kind not in (3, 7) or not info.loaded_pdb):
            return None
        ident = pdb_id(info.guid, info.age)
        # A standalone PDB has no backing image in DbgHelp and can set PdbUnmatched
        # even with the correct GUID/age. In that case we loaded the chosen file directly.
        if ident != expected or (info.unmatched and direct_path is None):
            return None
        if direct_path is not None and Path(info.loaded_pdb) != direct_path:
            try:
                if not direct_path.samefile(info.loaded_pdb):
                    return None
            except OSError:
                # IMAGEHLP_MODULEW64 holds only 255 path characters plus the terminator.
                reported = os.path.normcase(info.loaded_pdb)
                if len(reported) != 255 or not os.path.normcase(direct_path).startswith(reported):
                    return None
        return {"loaded_pdb": info.loaded_pdb, "loaded_pdb_id": ident, "symbol_type": info.kind}

    def resolve_image(self, image, addresses):
        override = self.overrides.get(image.name.casefold())
        candidates = {p: self.file_id(p) for p in ([override] if override else self.candidates(image))}
        match = override or next((p for p, ident in candidates.items() if ident and ident == image.pdb), None)
        status = "not-found"
        if candidates:
            status = "mismatch" if any(candidates.values()) else "unreadable"
        evidence = {"module": image.name, "path": image.path, "base": image.base, "image_bytes": image.size,
                    "image_pdb_id": image.pdb, "pdb_candidates": [
                        {"file": str(p), "id": ident, "matches_image": bool(ident and ident == image.pdb)}
                        for p, ident in candidates.items()]}
        if image.header_error:
            evidence["header_error"] = image.header_error
        load_paths = [Path(image.path)]
        if match and candidates[match]:
            status = "load-failed"
            load_paths.append(match)  # also supports renamed PDBs
        if override:
            # Never let an embedded path or another module borrow this override.
            evidence["symbols_for"] = str(override)
            load_paths = []
            if candidates[override]:
                layout = evidence["layout_check"] = check_pdb_layout(image, override)
                if layout["status"] in ("match", "unavailable"):
                    load_paths.append(override)
                else:
                    status = "layout-" + layout["status"]
        needed(self.dbg.SymSetSearchPathW(self.session, str(match.parent) if match else "."))
        loaded = 0
        source = None
        try:
            for path in load_paths:
                if loaded:
                    self.dbg.SymUnloadModule64(self.session, loaded)
                loaded = self.dbg.SymLoadModuleExW(self.session, None, str(path), None, image.base, image.size, None, 0)
                if match:
                    info = self.loaded_pdb(loaded, image, candidates[match], match if path == match else None)
                    if info:
                        evidence.update(info)
                        status = "pdb-unverified" if override else "accepted"
                        source = "pdb-unverified" if override else "pdb"
                        break
            evidence["pdb_status"] = status
            if override:
                if source:
                    check = evidence["layout_check"]["status"]
                    evidence["warning"] = (f"{image.name} uses {override.name} as pdb-unverified "
                                           f"(layout {check}). The caller vouches for code equivalence.")
                else:
                    evidence["warning"] = f"{image.name} rejected {override.name} ({status}). Using export fallback."
            exports = image.exports() if addresses else []
            export_addresses = [addr for addr, _ in exports]
            storage = ct.create_string_buffer(ct.sizeof(SymbolInfo) + 4096 * ct.sizeof(ct.c_wchar))
            symbol = SymbolInfo.from_buffer(storage)
            symbol.size, symbol.capacity = ct.sizeof(SymbolInfo), 4096
            displacement = QWORD()
            resolved = {}
            for addr in addresses:
                if (source and self.dbg.SymFromAddrW(self.session, addr, ct.byref(displacement),
                                                     ct.byref(symbol)) and symbol.module == image.base):
                    name = ct.wstring_at(ct.addressof(symbol) + SymbolInfo.name.offset, symbol.length)
                    resolved[addr] = (self.undecorate(name), source)
                else:
                    i = bisect_right(export_addresses, addr) - 1
                    resolved[addr] = ((self.undecorate(exports[i][1]), "nearest-export") if i >= 0 else
                                      ("(unresolved)", "unresolved"))
            return evidence, resolved
        finally:
            if loaded:
                self.dbg.SymUnloadModule64(self.session, loaded)

    def resolve(self, images, addresses):
        evidence, functions = [], {}
        with DBG_LOCK, ExitStack() as cleanup:
            original = self.dbg.SymGetOptions()
            cleanup.callback(self.dbg.SymSetOptions, original)
            # UNDNAME, IGNORE_CVREC path, FAIL_CRITICAL_ERRORS, EXACT_SYMBOLS, IGNORE_NT_SYMPATH,
            # NO_PROMPTS, IGNORE_IMAGEDIR, DISABLE_SYMSRV_AUTODETECT, READONLY_CACHE. No deferred loads.
            self.dbg.SymSetOptions(0x2 | 0x80 | 0x200 | 0x400 | 0x1000 | 0x80000 | 0x200000 | 0x2000000 | 0x4000000)
            needed(self.dbg.SymInitializeW(self.session, ".", False))
            cleanup.callback(self.dbg.SymCleanup, self.session)
            for image in images:
                record, functions[image] = self.resolve_image(image, addresses.get(image, ()))
                evidence.append(record)
            considered = {Path(p["file"]) for rec in evidence for p in rec["pdb_candidates"]}
            self.unused_files = [{"file": str(p), "id": self.file_id(p)} for p in self.paths
                                 if p.is_file() and p not in considered]
        seen = {record["module"].casefold() for record in evidence}
        self.unused_overrides = [{"module": module, "file": str(path), "warning": f"No loaded image named {module}."}
                                 for module, path in self.overrides.items() if module not in seen]
        warnings = defaultdict(list)
        for record in [*evidence, *self.unused_overrides]:
            if "warning" in record:
                warnings[record["module"].casefold()].append(record["warning"])
        for messages in warnings.values():
            print("WARNING", *dict.fromkeys(messages), file=sys.stderr)
        return evidence, functions


def module_name(image):
    return image.name if isinstance(image, Image) else image


class SampledThread:
    def __init__(self, tid, name, handle, stack_bytes):
        self.tid, self.name, self.handle = tid, name, handle
        self.storage = ct.create_string_buffer(ct.sizeof(Context) + 15)
        self.context = Context.from_address((ct.addressof(self.storage) + 15) & ~15)
        self.context.flags = 0x100003  # CONTEXT_AMD64 | CONTROL | INTEGER
        self.context_ptr = ct.pointer(self.context)
        self.stack = (ct.c_ubyte * stack_bytes)()
        self.stack_view = memoryview(self.stack).cast("B")
        self.stack_range = (0, 0)
        self.count, self.cycle = ct.c_size_t(), QWORD()
        self.count_ptr, self.cycle_ptr = ct.pointer(self.count), ct.pointer(self.cycle)
        self.suspended_ns = array("Q")
        self.weights = defaultdict(lambda: [0, 0])  # (image, IP, owner, caller IP) -> [samples, cycles]
        self.chain_weights = defaultdict(lambda: [0, 0])  # leaf first, including infrastructure
        self.failures = defaultdict(int)
        self.active = True
        self.gap = False
        self.start_times = self.end_times = None
        self.last_cycle = None

    def begin(self):
        self.start_times = thread_times(self.handle)
        self.active = not self.start_times[1]
        self.last_cycle = cycles(self.handle)

    def capture(self, modules, chain_depth=0):
        handle = self.handle
        before = time.perf_counter_ns()
        if kernel.SuspendThread(handle) == INVALID:
            self.failures["suspend"] += 1
            self.gap = True
            self.active = not thread_times(handle)[1]
            return
        try:
            got_context = kernel.GetThreadContext(handle, self.context_ptr)
            self.count.value = 0
            if got_context and self.stack:
                rsp = self.context.rsp
                size = len(self.stack)
                low, high = self.stack_range
                if low <= rsp < high:
                    size = min(size, high - rsp)
                kernel.ReadProcessMemory(modules.process, rsp, self.stack, size, self.count_ptr)
            got_cycles = kernel.QueryThreadCycleTime(handle, self.cycle_ptr)
        finally:
            # Undo exactly our one suspend, including when the thread was already suspended.
            while kernel.ResumeThread(handle) == INVALID:
                if thread_times(handle)[1]:
                    break
                time.sleep(0)
        self.suspended_ns.append(time.perf_counter_ns() - before)
        if not got_cycles:
            self.failures["cycles"] += 1
            # A later successful reading must not assign an interval spanning a missed sample.
            self.gap = True
            return
        delta = self.cycle.value - self.last_cycle
        self.last_cycle = self.cycle.value
        if self.gap:
            self.weights[("unobserved", 0, "no-owner", 0)][1] += delta
            self.gap = False
            delta = 0
        if not got_context:
            self.failures["context"] += 1
            self.weights[("unobserved", 0, "no-owner", 0)][1] += delta
            self.active = not thread_times(handle)[1]
            return
        rip = self.context.rip
        image = modules.locate(rip)
        owner, caller = image, rip
        callers = []
        if self.stack:
            if self.count.value < size:
                self.failures["short_stack_read"] += 1
                # Near StackBase a full read can cross into an inaccessible page. Learn the
                # region after resuming so the next sample still needs just one stack read.
                info = MemoryInfo()
                if kernel.VirtualQueryEx(modules.process, rsp, ct.byref(info), ct.sizeof(info)) and info.base:
                    self.stack_range = (info.base, info.base + info.size)
            offset = (-rsp) % 8
            length = max(0, self.count.value - offset) // 8 * 8
            callers = modules.callers(self.stack_view[offset:offset + length].cast("Q"))
        if INFRA.fullmatch(module_name(image)):
            owner, caller = next(((m, ip) for m, ip in callers if not INFRA.fullmatch(m.name)), ("no-owner", 0))
        tally = self.weights[(image, rip, owner, caller)]
        tally[0] += 1
        tally[1] += delta
        if chain_depth:
            chain = ((image, rip), *callers[:chain_depth])
            tally = self.chain_weights[chain]
            tally[0] += 1
            tally[1] += delta

    def finish(self):
        self.end_times = thread_times(self.handle)  # handle remains valid after thread/process exit
        tail = cycles(self.handle) - self.last_cycle
        if tail:
            self.weights[("unobserved", 0, "no-owner", 0)][1] += tail


def select_threads(pid, resources, patterns, top, main, stack_bytes):
    candidates = []
    for tid in thread_ids(pid):
        handle = kernel.OpenThread(THREAD_RIGHTS, False, tid)
        if handle:
            own_handle(resources, handle)
            if kernel.GetProcessIdOfThread(handle) != pid:
                continue  # id recycled between Toolhelp and OpenThread
            times = thread_times(handle)
            if not times[1]:
                candidates.append((tid, thread_name(handle), handle, times))
    chosen = {tid for tid, name, _, _ in candidates if any(p.search(name) for p in patterns)}
    main_source = None
    if main and candidates:
        tid = window_thread(pid)
        main_source = "Valve001"
        if tid not in {row[0] for row in candidates}:
            tid = min(candidates, key=lambda row: row[3][0])[0]
            main_source = "oldest"
        chosen.add(tid)
    if top:
        time.sleep(.25)
        activity = []
        for tid, _, handle, before in candidates:
            after = thread_times(handle)
            if not after[1]:
                activity.append((sum(after[2:]) - sum(before[2:]), tid))
        chosen.update(tid for _, tid in sorted(activity, reverse=True)[:top])
    all_threads = not (patterns or top or main)
    selected = [SampledThread(tid, name, handle, stack_bytes) for tid, name, handle, _ in candidates
                if all_threads or tid in chosen]
    if not selected:
        raise ValueError("no accessible threads matched the selection")
    return selected, main_source


class Sampler:
    """Prepare before the first marker, start at it, stop at the second, then report."""
    def __init__(self, pid, *, threads=(), top=None, main=False, hz=500, seconds=None,
                 stack_scan=False, stack_bytes=4096, symbols=(), groups=(), functions=20,
                 chains=0, chain_rows=40, chain_leaf=(), symbols_for=()):
        if os.name != "nt" or ct.sizeof(PTR) != 8:
            raise OSError("requires native x64 Windows Python")
        if not 0 < pid < INVALID or pid == os.getpid():
            raise ValueError("give a positive process id other than the sampler's own")
        if not math.isfinite(hz) or hz <= 0 or (seconds is not None and (not math.isfinite(seconds) or seconds <= 0)):
            raise ValueError("hz and seconds must be finite and positive")
        if (top is not None and top < 1) or functions < 1 or not 8 <= stack_bytes <= 1024**2:
            raise ValueError("top and functions must be positive; stack size must be 8 to 1048576 bytes")
        if not isinstance(chains, int) or not 0 <= chains <= 8:
            raise ValueError("--chains must be 0 to 8")
        if not isinstance(chain_rows, int) or chain_rows < 1:
            raise ValueError("--chain-rows must be positive")
        self.chain_depth, self.chain_rows = chains, chain_rows
        patterns = (chain_leaf,) if isinstance(chain_leaf, str) else chain_leaf
        self.chain_filters = [re.compile(p, re.I) for p in patterns]
        if self.chain_filters and not chains:
            raise ValueError("use --chains 1 through 8 with --chain-leaf")
        self.symbols_for = symbol_overrides(symbols_for)
        self.pid, self.hz, self.seconds, self.limit = pid, hz, seconds, functions
        self.stack_bytes = stack_bytes if stack_scan or chains else 0
        patterns = [re.compile(p, re.I) for p in threads]
        self.symbol_paths = [Path(p).resolve(strict=True) for p in symbols]
        if any(not p.is_dir() and p.suffix.lower() != ".pdb" for p in self.symbol_paths):
            raise ValueError("a symbol path must be a PDB or a directory")
        self.resources = ExitStack()
        self.worker = None
        self.ready = threading.Event()
        self.done = threading.Event()
        self.closed = False
        self.error = None
        self.result = None
        self.sweeps = 0
        try:
            process = own_handle(self.resources, kernel.OpenProcess(PROCESS_RIGHTS, False, pid))
            check_architecture(PTR(-1))  # current process pseudo-handle
            check_architecture(process)
            self.modules = Modules(process, groups)
            self.threads, self.main_source = select_threads(pid, self.resources, patterns, top, main, self.stack_bytes)
            self.stop_handle = own_handle(self.resources, kernel.CreateEventW(None, True, False, None))
            # High-resolution waits on Windows 10+. Older kernels can still use a regular timer.
            timer_rights = 0x100002  # SYNCHRONIZE | TIMER_MODIFY_STATE
            timer = kernel.CreateWaitableTimerExW(None, None, 2, timer_rights)
            self.timer = own_handle(self.resources, timer or kernel.CreateWaitableTimerExW(None, None, 0, timer_rights))
            self.wait_handles = (PTR * 2)(self.stop_handle, self.timer)
        except BaseException:
            self.resources.close()
            raise

    def start(self):
        if self.worker is not None or self.closed:
            raise RuntimeError("a Sampler measures one window")
        self.worker = threading.Thread(target=self._run, name="CPU sampler")
        self.worker.start()
        self.ready.wait()
        if self.error:
            self.wait()
        return self

    def _run(self):
        try:
            for thread in self.threads:
                thread.begin()
            begin = time.perf_counter()
            own_cpu, process_cpu = time.thread_time(), time.process_time()
            end = begin + self.seconds if self.seconds is not None else math.inf
            period = 1 / self.hz
            due = begin + period
            self.ready.set()
            while True:
                delay = max(1, int((min(due, end) - time.perf_counter()) * 1e7))
                interval = ct.c_int64(-delay)  # relative, 100 ns
                needed(kernel.SetWaitableTimer(self.timer, ct.byref(interval), 0, None, None, False))
                wake = kernel.WaitForMultipleObjects(2, self.wait_handles, False, INVALID)
                if wake not in (0, 1):
                    raise win_error()
                for thread in self.threads:
                    if thread.active:
                        thread.capture(self.modules, self.chain_depth)
                self.sweeps += 1
                now = time.perf_counter()
                if wake == 0 or now >= end or not any(t.active for t in self.threads):
                    break
                due += period * max(1, math.floor((now - due) / period) + 1)
            for thread in self.threads:
                thread.finish()
            self.elapsed = time.perf_counter() - begin
            self.sampler_cpu_ms = (time.thread_time() - own_cpu) * 1000
            self.process_cpu_ms = (time.process_time() - process_cpu) * 1000
        except BaseException as exc:
            self.error = exc
        finally:
            self.ready.set()
            self.done.set()

    def wait(self):
        if self.worker is None:
            raise RuntimeError("start the sampler first")
        self.done.wait()
        self.worker.join()
        if not self.closed:
            self.resources.close()
            self.modules.caller.cache_clear()
            self.modules.code_page.cache_clear()
            self.closed = True
        if self.error:
            raise self.error

    def stop(self):
        if self.worker and not self.closed:
            needed(kernel.SetEvent(self.stop_handle))
            self.wait()

    def close(self):
        try:
            self.stop()
        finally:
            self.resources.close()
            self.closed = True

    def __enter__(self):
        return self

    def __exit__(self, *_):
        self.close()

    def report(self):
        if self.result is not None:
            return self.result
        if self.worker is None or self.worker.is_alive():
            raise RuntimeError("stop or wait for the sampling window before report()")
        self.wait()
        addresses = defaultdict(set)
        for thread in self.threads:
            for image, ip, owner, caller in thread.weights:
                for module, addr in ((image, ip), (owner, caller)):
                    if isinstance(module, Image):
                        addresses[module].add(addr)
            for chain in thread.chain_weights:
                for module, addr in chain:
                    if isinstance(module, Image):
                        addresses[module].add(addr)
        symbols = Symbols(self.symbol_paths, self.symbols_for)
        evidence, names = symbols.resolve(self.modules.history, addresses)
        rows = [self._thread_report(t, names) for t in self.threads]
        durations = [ns for t in self.threads for ns in t.suspended_ns]
        self.result = {"format": "cpu-sampler-1", "pid": self.pid, "seconds": self.elapsed, "requested_hz": self.hz,
                       "sweeps": self.sweeps, "achieved_hz": self.sweeps / self.elapsed, "main_source": self.main_source,
                       "stack_bytes": self.stack_bytes, "sampler_cpu_ms": self.sampler_cpu_ms,
                       "chain_depth": self.chain_depth, "chain_rows": self.chain_rows,
                       "chain_leaf": [p.pattern for p in self.chain_filters],
                       "sampler_cpu_ms_per_second": self.sampler_cpu_ms / self.elapsed,
                       "profiler_process_cpu_ms": self.process_cpu_ms, **suspend_stats(durations),
                       "no_owner_samples": sum(r["no_owner_samples"] for r in rows),
                       "threads": sorted(rows, key=lambda r: -r["cpu_ms_per_second"]), "modules": evidence,
                       "unused_symbol_files": symbols.unused_files, "unused_symbols_for": symbols.unused_overrides}
        return self.result

    def _thread_report(self, thread, names):
        kernel_ms = (thread.end_times[2] - thread.start_times[2]) / 10000
        user_ms = (thread.end_times[3] - thread.start_times[3]) / 10000
        total_cycles = sum(tally[1] for tally in thread.weights.values())
        samples = sum(tally[0] for tally in thread.weights.values())
        buckets = defaultdict(lambda: defaultdict(lambda: [0, 0]))
        def add(kind, key, count, weight):
            row = buckets[kind][key]
            row[0] += count
            row[1] += weight

        def group(image):
            if isinstance(image, Image):
                return self.modules.groups.classify(image.name, image.path)
            return self.modules.groups.classify(image)

        def function(image, addr):
            return names[image][addr] if isinstance(image, Image) else ("(unresolved)", "unresolved")

        for (image, ip, owner, caller), (count, weight) in thread.weights.items():
            leaf = function(image, ip)
            add("by_group", (group(image),), count, weight)
            add("by_owner_group", (group(owner),), count, weight)
            add("by_module", (image,), count, weight)
            add("by_owner_module", (owner,), count, weight)
            add("top_functions", (image, *leaf), count, weight)
            add("top_owner_functions", (owner, *function(owner, caller)), count, weight)
            add("top_owner_pairs", (owner, image, *leaf), count, weight)
        result = {"tid": thread.tid, "name": thread.name, "user_ms": user_ms, "kernel_ms": kernel_ms,
                  "cpu_ms_per_second": (user_ms + kernel_ms) / self.elapsed, "cycles": total_cycles,
                  "samples": samples, "achieved_hz": samples / self.elapsed, "exited": bool(thread.end_times[1]),
                  "failures": dict(thread.failures), **suspend_stats(thread.suspended_ns),
                  "no_owner_samples": buckets["by_owner_module"].get(("no-owner",), (0, 0))[0],
                  "unweighted_cpu_ms": 0 if total_cycles else user_ms + kernel_ms}
        fields = {"by_group": ("group",), "by_owner_group": ("group",), "by_module": ("module",),
                  "by_owner_module": ("module",), "top_functions": ("module", "function", "source"),
                  "top_owner_functions": ("module", "function", "source"),
                  "top_owner_pairs": ("owner_module", "module", "function", "source")}
        for kind, keys in fields.items():
            rows = []
            for values, (count, weight) in buckets[kind].items():
                share = weight / total_cycles if total_cycles else 0.0
                row = dict(samples=count, cycles=weight, share=share, ms=share * (user_ms + kernel_ms))
                for key, value in zip(keys, values):
                    if isinstance(value, Image):
                        row[key], row[key + "_base"] = value.name, value.base
                    else:
                        row[key] = value
                rows.append(row)
            rows.sort(key=lambda r: (-r["cycles"], -r["samples"]))
            result[kind] = rows[:self.limit] if kind.startswith("top_") else rows
        result.update(chain_tables(thread.chain_weights, function, total_cycles, user_ms + kernel_ms,
                                   self.chain_rows, self.chain_filters))
        return result


def chain_tables(raw_chains, resolve, total_cycles, cpu_ms, limit, filters):
    """Aggregate after symbolization. A filter sees every chain, before any row limit."""
    weights = defaultdict(lambda: [0, 0])
    def resolved_frame(image, ip):
        name, source = resolve(image, ip)
        # Two unidentified addresses cannot establish that this was the same function.
        return image, name, source, ip if source == "unresolved" else None

    for raw, (count, cycles_used) in raw_chains.items():
        frames = (resolved_frame(image, ip) for image, ip in raw)
        chain = tuple(frame for frame, _ in groupby(frames))
        tally = weights[chain]
        tally[0] += count
        tally[1] += cycles_used

    def metrics(count, cycles_used):
        share = cycles_used / total_cycles if total_cycles else 0.0
        return {"samples": count, "cycles": cycles_used, "share": share, "ms": cpu_ms * share}

    def describe(frame):
        module, name, source, address = frame
        result = {"symbol": f"{module_name(module)}!{name}", "source": source}
        if address is not None:
            result["address"] = address
        if isinstance(module, Image):
            result["module_base"] = module.base
        return result

    top = []
    through = {}
    for chain, (count, cycles_used) in sorted(weights.items(), key=lambda item: (-item[1][1], -item[1][0])):
        # A recursive function or two matching expressions still get this chain once.
        matches = []
        if filters:
            for frame in dict.fromkeys(chain):
                module, name, _, _ = frame
                if any(p.search(name) or p.search(f"{module_name(module)}!{name}") for p in filters):
                    matches.append(frame)
        if len(top) >= limit and not matches:
            continue
        row = {**metrics(count, cycles_used), "chain": [describe(frame) for frame in chain]}
        if len(top) < limit:
            top.append(row)
        for frame in matches:
            if frame not in through:
                through[frame] = {**describe(frame), "samples": 0, "cycles": 0, "chains": []}
            group = through[frame]
            group["samples"] += count
            group["cycles"] += cycles_used
            if len(group["chains"]) < limit:
                group["chains"].append(row)
    result = {"top_chains": top}
    if filters:
        for group in through.values():
            group.update(metrics(group["samples"], group["cycles"]))
        result["chains_through"] = sorted(through.values(), key=lambda group: (-group["cycles"], -group["samples"]))
    return result


def suspend_stats(nanoseconds):
    return {"suspend_median_us": median(nanoseconds) / 1000 if nanoseconds else None,
            "suspend_worst_us": max(nanoseconds) / 1000 if nanoseconds else None}


def show(result):
    print(f'{result["seconds"]:.3f} s, {result["achieved_hz"]:.1f} sweeps/s, '
          f'sampler {result["sampler_cpu_ms_per_second"]:.1f} CPU ms/s, {result["no_owner_samples"]} unowned samples')
    if result["suspend_median_us"] is not None:
        print(f'Suspend through resume: median {result["suspend_median_us"]:.1f} us, '
              f'worst {result["suspend_worst_us"]:.1f} us')
    print("    TID   User ms  Kernel ms  CPU ms/s  Samples  Thread / largest owner group")
    for row in result["threads"]:
        first = next(iter(row["by_owner_group"]), None)
        group = f'{first["group"]} {first["share"]:.1%}' if first else "-"
        print(f'{row["tid"]:7} {row["user_ms"]:9.2f} {row["kernel_ms"]:10.2f} {row["cpu_ms_per_second"]:9.2f}'
              f' {row["samples"]:8}  {row["name"] or "(unnamed)"} / {group}')
    for record in result["modules"]:
        if record["pdb_candidates"] and "symbols_for" not in record:
            print(f'{record["module"]}: PDB {record["pdb_status"]}')
    for item in result["unused_symbol_files"]:
        print(f'{Path(item["file"]).name}: no matching image')
    if result.get("chain_depth"):
        for thread in result["threads"]:
            print(f'\nThread {thread["tid"]} {thread["name"] or "(unnamed)"}')
            show_chains(thread["top_chains"])
            for group in thread.get("chains_through", ()):
                print(f'Through {group["symbol"]} [{group["source"]}]  {group["ms"]:.3f} ms ({group["share"]:.2%})')
                show_chains(group["chains"])


def show_chains(rows):
    print("    CPU ms    Share  Samples       Cycles  Leaf <- callers")
    for row in rows:
        path = " <- ".join(f'{f["symbol"]} [{f["source"]}]' for f in row["chain"])
        print(f'{row["ms"]:10.3f} {row["share"]:8.2%} {row["samples"]:8} {row["cycles"]:12}  {path}')


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("process_id", nargs="?", type=int)
    parser.add_argument("--pid", type=int)
    parser.add_argument("--threads", action="append", default=[], metavar="REGEX")
    parser.add_argument("--top", type=int)
    parser.add_argument("--main", action="store_true")
    parser.add_argument("--hz", type=float, default=500)
    parser.add_argument("--seconds", type=float, default=5)
    parser.add_argument("--stack-scan", action="store_true")
    parser.add_argument("--stack-bytes", type=int, default=4096)
    parser.add_argument("--chains", type=int, default=0, metavar="N", help="record up to N scanned callers (0 to 8)")
    parser.add_argument("--chain-rows", type=int, default=40, metavar="N", help="row limit for each chain table")
    parser.add_argument("--chain-leaf", action="append", default=[], metavar="REGEX",
                        help="report chains containing a matching function at any position")
    parser.add_argument("--symbols", action="append", default=[], type=Path, metavar="PATH")
    parser.add_argument("--symbols-for", action="append", default=[], metavar="MODULE=PDB",
                        help="use one explicitly vouched-for PDB for this image")
    parser.add_argument("--group", action="append", default=[], metavar="NAME=REGEX")
    parser.add_argument("--functions", type=int, default=20)
    parser.add_argument("--out", type=Path)
    args = parser.parse_args(argv)
    if (args.pid is None) == (args.process_id is None):
        parser.error("give a process id once, as PID or --pid PID")
    try:
        with Sampler(args.pid if args.pid is not None else args.process_id, threads=args.threads, top=args.top,
                     main=args.main, hz=args.hz, seconds=args.seconds, stack_scan=args.stack_scan,
                     stack_bytes=args.stack_bytes, symbols=args.symbols, groups=args.group,
                     functions=args.functions, chains=args.chains, chain_rows=args.chain_rows,
                     chain_leaf=args.chain_leaf, symbols_for=args.symbols_for) as sampler:
            sampler.start()
            sampler.wait()
            result = sampler.report()
        if args.out:
            args.out.write_text(json.dumps(result, indent=2, allow_nan=False) + "\n", encoding="utf-8")
        show(result)
    except (OSError, ValueError, re.error, KeyboardInterrupt) as exc:
        print(f"cpu_sampler: {exc}", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
