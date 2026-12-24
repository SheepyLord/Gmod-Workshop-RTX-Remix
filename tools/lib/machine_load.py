"""What other programs do with this computer while a test game runs.

A crash of a test game says something about our code only when the machine was quiet (the user, 2026-12-23): another
game, a build or full memory can bring a game or the graphics card down as well. poc_session.py keeps a Watch beside
every run and writes what it saw into the run's record. Started by hand, this program says whether the machine is quiet
now, or waits until it is.
"""
from __future__ import annotations

import argparse
import ctypes
import datetime as _dt
import json
import os
import re
import sys
import threading
import time
from ctypes import wintypes

INTERVAL = 5.0         # seconds between two samples of a Watch
BEFORE_FAILURE = 60.0  # the samples of this many seconds before a failure decide what it is worth

# From these on other programs keep the machine busy.
GPU_ONE = 10.0         # percent of one of the graphics card's engines, by one program
GPU_ALL = 20.0         # the same by all of them together
CPU_ALL = 30.0         # percent of the whole processor, by all of them together
RAM_FREE_MIB = 4096    # below this much free memory
COMMIT_FREE_MIB = 8192  # and below this much left to promise
GAMES = {"gmod.exe", "gmod_win64.exe", "hl2.exe"}  # a second one counts whatever it is doing
SERVANTS = {"dwm.exe", "csrss.exe", "system"}      # they draw for whoever has a window, the test game included


# ---------------------------------------------------------------- what Windows knows

PDH_FMT_DOUBLE = 0x200
PDH_MORE_DATA = 0x800007D2
GPU_COUNTER = r"\GPU Engine(*)\Utilization Percentage"
GPU_INSTANCE = re.compile(r"pid_(\d+)_")
PROCESS_QUERY_LIMITED_INFORMATION = 0x1000


class _Value(ctypes.Structure):
    _fields_ = [("status", wintypes.DWORD), ("value", ctypes.c_double)]


class _Item(ctypes.Structure):
    _fields_ = [("name", wintypes.LPWSTR), ("value", _Value)]


class _Entry(ctypes.Structure):
    _fields_ = [("size", wintypes.DWORD), ("usage", wintypes.DWORD), ("pid", wintypes.DWORD),
                ("heap", ctypes.c_size_t), ("module", wintypes.DWORD), ("threads", wintypes.DWORD),
                ("parent", wintypes.DWORD), ("priority", wintypes.LONG), ("flags", wintypes.DWORD),
                ("name", wintypes.WCHAR * 260)]


class _Memory(ctypes.Structure):
    _fields_ = [("length", wintypes.DWORD), ("load", wintypes.DWORD)] + [
        (name, ctypes.c_uint64) for name in ("total", "available", "commit_total", "commit_available",
                                             "virtual_total", "virtual_available", "extended")]


if sys.platform == "win32":
    _kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    _kernel.CreateToolhelp32Snapshot.restype = wintypes.HANDLE
    _kernel.CreateToolhelp32Snapshot.argtypes = [wintypes.DWORD, wintypes.DWORD]
    _kernel.Process32FirstW.argtypes = _kernel.Process32NextW.argtypes = [wintypes.HANDLE, ctypes.POINTER(_Entry)]
    _kernel.OpenProcess.restype = wintypes.HANDLE
    _kernel.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
    _kernel.GetProcessTimes.argtypes = [wintypes.HANDLE] + [ctypes.POINTER(wintypes.FILETIME)] * 4
    _kernel.GetSystemTimes.argtypes = [ctypes.POINTER(wintypes.FILETIME)] * 3
    _kernel.CloseHandle.argtypes = [wintypes.HANDLE]


def _ticks(value: wintypes.FILETIME) -> int:
    return (value.dwHighDateTime << 32) | value.dwLowDateTime


def process_entries() -> dict[int, tuple[int, str]]:
    """Every process: its parent and its file's name."""
    snapshot = _kernel.CreateToolhelp32Snapshot(2, 0)
    entry, found = _Entry(size=ctypes.sizeof(_Entry)), {}
    try:
        more = _kernel.Process32FirstW(snapshot, ctypes.byref(entry))
        while more:
            found[entry.pid] = (entry.parent, entry.name)
            more = _kernel.Process32NextW(snapshot, ctypes.byref(entry))
    finally:
        _kernel.CloseHandle(snapshot)
    return found


def process_times(pids) -> dict[int, int]:
    """The processor time each has used, in units of 100 ns; those this account may not ask about are left out."""
    found = {}
    for pid in pids:
        handle = _kernel.OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, False, pid)
        if not handle:
            continue
        made, ended, kernel, user = (wintypes.FILETIME() for _ in range(4))
        if _kernel.GetProcessTimes(handle, *(ctypes.byref(t) for t in (made, ended, kernel, user))):
            found[pid] = _ticks(kernel) + _ticks(user)
        _kernel.CloseHandle(handle)
    return found


def system_times() -> tuple[int, int]:
    """Idle and total time of all logical processors together, in units of 100 ns."""
    idle, kernel, user = (wintypes.FILETIME() for _ in range(3))
    _kernel.GetSystemTimes(*(ctypes.byref(t) for t in (idle, kernel, user)))
    return _ticks(idle), _ticks(kernel) + _ticks(user)  # kernel time includes the idle time


def free_memory() -> tuple[int, int]:
    """Free memory and what is left to promise, in MiB."""
    status = _Memory(length=ctypes.sizeof(_Memory))
    _kernel.GlobalMemoryStatusEx(ctypes.byref(status))
    return status.available >> 20, status.commit_available >> 20


class GpuCounter:
    """Each program's share of the graphics card since the last reading: the most of any one engine (3D, compute, copy,
    video). Windows' performance counter behind the Task Manager, for every maker's card."""

    def __init__(self):
        self.counter = None
        try:
            self.pdh = ctypes.WinDLL("pdh.dll")
        except OSError:
            return
        for name in ("PdhAddEnglishCounterW", "PdhCollectQueryData", "PdhGetFormattedCounterArrayW"):
            getattr(self.pdh, name).restype = wintypes.DWORD
        self.query, counter = wintypes.HANDLE(), wintypes.HANDLE()
        if self.pdh.PdhOpenQueryW(None, None, ctypes.byref(self.query)):
            return
        if self.pdh.PdhAddEnglishCounterW(self.query, GPU_COUNTER, None, ctypes.byref(counter)):
            return
        self.counter = counter
        self.pdh.PdhCollectQueryData(self.query)

    def read(self) -> dict[int, float] | None:
        if self.counter is None or self.pdh.PdhCollectQueryData(self.query):
            return None
        size, count = wintypes.DWORD(), wintypes.DWORD()
        ask = lambda into: self.pdh.PdhGetFormattedCounterArrayW(  # noqa: E731
            self.counter, PDH_FMT_DOUBLE, ctypes.byref(size), ctypes.byref(count), into)
        if ask(None) != PDH_MORE_DATA:
            return None
        room = (ctypes.c_byte * size.value)()
        if ask(room):
            return None
        shares: dict[int, float] = {}
        for item in ctypes.cast(room, ctypes.POINTER(_Item * count.value)).contents:
            match = GPU_INSTANCE.match(item.name or "")
            if match:
                pid = int(match[1])
                shares[pid] = max(shares.get(pid, 0.0), item.value.value)
        return shares


# ---------------------------------------------------------------- one sample

def family(entries: dict[int, tuple[int, str]], roots) -> set[int]:
    """The roots and everything they started, directly or not."""
    ours, grown = {pid for pid in roots if pid in entries}, True
    while grown:
        more = {pid for pid, (parent, _) in entries.items() if parent in ours and pid not in ours}
        ours |= more
        grown = bool(more)
    return ours


class Meter:
    """Samples what everybody else did since the last sample. `roots`: this test's own processes, whose load and whose
    children's load does not count; without them the caller's own process."""

    def __init__(self, roots=None):
        self.roots = [os.getpid()] if roots is None else list(roots)
        self.gpu = GpuCounter()
        self.system, self.times = system_times(), process_times(process_entries())

    def sample(self) -> dict:
        entries = process_entries()
        ours = family(entries, self.roots)
        system, times, gpu = system_times(), process_times(entries), self.gpu.read()
        total = max(system[1] - self.system[1], 1)
        busy = total - (system[0] - self.system[0])
        spent = {pid: max(used - self.times.get(pid, used), 0) for pid, used in times.items()}
        self.system, self.times = system, times
        programs: dict[str, list[float]] = {}
        for pid, (_, name) in entries.items():
            if pid == 0 or pid in ours:
                continue
            share = programs.setdefault(name, [0.0, 0.0])
            share[0] = max(share[0], (gpu or {}).get(pid, 0.0))
            share[1] += 100.0 * spent.get(pid, 0) / total
        ram, commit = free_memory()
        others = busy - sum(spent.get(pid, 0) for pid in ours)
        listed = [{"name": name, "gpu_pct": round(share[0], 1), "cpu_pct": round(share[1], 1)}
                  for name, share in programs.items() if share[0] >= 1.0 or share[1] >= 2.0]
        return {"utc": _dt.datetime.now(_dt.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
                "gpu_others_pct": None if gpu is None else
                round(sum(share[0] for name, share in programs.items() if name.lower() not in SERVANTS), 1),
                "cpu_others_pct": round(max(100.0 * others / total, 0.0), 1),
                "ram_free_mib": ram, "commit_free_mib": commit,
                "other_games": sorted({name for pid, (_, name) in entries.items()
                                       if name.lower() in GAMES and pid not in ours}),
                "programs": sorted(listed, key=lambda p: -max(p["gpu_pct"], p["cpu_pct"]))[:8]}


def reasons(sample: dict) -> list[str]:
    """Why the machine was not quiet in this sample; nothing when it was."""
    found = [f"another game is open: {name}" for name in sample["other_games"]]
    games = {name.lower() for name in sample["other_games"]}
    heavy = [p for p in sample["programs"] if p["gpu_pct"] >= GPU_ONE and p["name"].lower() not in SERVANTS | games]
    found += [f"{p['name']} uses {p['gpu_pct']:.0f} % of the graphics card" for p in heavy]
    if not heavy and not games and (sample["gpu_others_pct"] or 0) >= GPU_ALL:
        found.append(f"other programs together use {sample['gpu_others_pct']:.0f} % of the graphics card")
    if sample["cpu_others_pct"] >= CPU_ALL:
        found.append(f"other programs use {sample['cpu_others_pct']:.0f} % of the processor")
    if sample["ram_free_mib"] < RAM_FREE_MIB:
        found.append(f"only {sample['ram_free_mib']} MiB of memory are free")
    if sample["commit_free_mib"] < COMMIT_FREE_MIB:
        found.append(f"only {sample['commit_free_mib']} MiB of memory can still be promised")
    return found


# ---------------------------------------------------------------- beside a run

def report(samples: list[tuple[float, dict]], failed_at: float | None = None) -> dict:
    """What a Watch saw. `quiet` is None when nothing was measured. After a failure it speaks of the minute before it, and
    `at_failure` holds the last sample from before the failure."""
    record: dict = {"samples": len(samples), "quiet": None, "why": []}
    if not samples:
        return record
    judged = samples
    if failed_at is not None:
        judged = [(at, s) for at, s in samples if failed_at - BEFORE_FAILURE <= at <= failed_at] or samples[-1:]
        record["at_failure"] = judged[-1][1]
    said: dict[str, None] = {}
    for _, sample in judged:
        for why in reasons(sample):
            said.setdefault(re.sub(r"\d+ (%|MiB)", r"# \1", why), None)
    # Each reason once, with the numbers of its worst sample.
    worst: dict[str, str] = {}
    for _, sample in judged:
        for why in reasons(sample):
            key, number = re.sub(r"\d+ (%|MiB)", r"# \1", why), re.search(r"\d+(?= (?:%|MiB))", why)
            old = re.search(r"\d+(?= (?:%|MiB))", worst.get(key, ""))
            less = "only" in why  # little memory: the smaller number is the worse
            if key not in worst or (number and old and (int(number[0]) < int(old[0])) == less and number[0] != old[0]):
                worst[key] = why
    record["quiet"], record["why"] = not said, [worst[key] for key in said]
    record["busy_samples"] = sum(1 for _, sample in samples if reasons(sample))
    record["gpu_measured"] = all(sample["gpu_others_pct"] is not None for _, sample in judged)
    peaks: dict[str, dict] = {}
    for _, sample in samples:
        for p in sample["programs"]:
            old = peaks.setdefault(p["name"], dict(p))
            for key in ("gpu_pct", "cpu_pct"):
                old[key] = max(old[key], p[key])
    record["programs"] = sorted(peaks.values(), key=lambda p: -max(p["gpu_pct"], p["cpu_pct"]))[:8]
    return record


def crash_evidence(machine: dict | None) -> str:
    """What a crash in a run with this record is worth."""
    if not machine or machine.get("quiet") is None:
        return "inconclusive: nobody measured whether the machine was quiet"
    if machine["quiet"] and not machine.get("gpu_measured", True):
        return "inconclusive: the graphics card's use by other programs could not be measured"
    if machine["quiet"]:
        return "the machine was quiet"
    return "inconclusive: the machine was busy (" + "; ".join(machine["why"]) + ")"


class Watch:
    """A thread that samples from before a game's start to its end."""

    def __init__(self, interval: float = INTERVAL, meter=Meter, clock=time.monotonic):
        self.interval, self.meter, self.clock = interval, meter, clock
        self.samples: list[tuple[float, dict]] = []
        self.failed_at: float | None = None
        self.error: str | None = None
        self.stopped = threading.Event()
        self.thread = threading.Thread(target=self.run, name="machine-watch", daemon=True)

    def run(self) -> None:
        try:
            meter, pause = self.meter(), min(self.interval, 1.0)  # the first one soon, before the game is up
            while not self.stopped.wait(pause):
                self.samples.append((self.clock(), meter.sample()))
                pause = self.interval
        except Exception as error:  # a test must not fail for its watcher
            self.error = f"{type(error).__name__}: {error}"

    def start(self) -> "Watch":
        self.thread.start()
        return self

    def failed(self) -> None:
        """Now something went wrong; only the first call counts."""
        if self.failed_at is None:
            self.failed_at = self.clock()

    def close(self) -> dict:
        self.stopped.set()
        self.thread.join(timeout=5)
        record = report(list(self.samples), self.failed_at)
        if self.error:
            record["error"] = self.error
        return record


# ---------------------------------------------------------------- by hand

def wait_quiet(limit: float, seconds: float = 3.0, needed: int = 3, meter=Meter, say=print, clock=time.monotonic,
               sleep=time.sleep) -> bool:
    """Samples every `seconds` until the machine was quiet `needed` times in a row, or the limit is over."""
    began, one, row, told = clock(), meter(), 0, None
    while True:
        sleep(seconds)
        why = reasons(one.sample())
        row = 0 if why else row + 1
        if row >= needed:
            return True
        if why and why != told:
            say("busy: " + "; ".join(why))
            told = why
        if clock() - began >= limit:
            return False


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(description="Is the machine quiet, so that a crash or a time measured now counts?")
    parser.add_argument("--seconds", type=float, default=3.0, help="how long to look (default 3)")
    parser.add_argument("--wait", type=float, metavar="LIMIT", help="wait up to LIMIT seconds until it is quiet for three looks")
    parser.add_argument("--json", action="store_true", help="print the sample")
    args = parser.parse_args(argv)
    if sys.platform != "win32":
        print("only on Windows", file=sys.stderr)
        return 2
    if args.wait is not None:
        quiet = wait_quiet(args.wait, args.seconds)
        print("quiet" if quiet else "still busy")
        return 0 if quiet else 1
    meter = Meter()
    time.sleep(args.seconds)
    sample = meter.sample()
    why = reasons(sample)
    if args.json:
        print(json.dumps({**sample, "quiet": not why, "why": why}, indent=1))
    else:
        print("quiet" if not why else "busy: " + "; ".join(why))
    if sample["gpu_others_pct"] is None:
        print("the graphics card's use could not be measured", file=sys.stderr)
        return 2
    return 1 if why else 0


if __name__ == "__main__":
    sys.exit(main())
