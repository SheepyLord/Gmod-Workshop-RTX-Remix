"""Read process counters over a timed character scene. No game access or commands."""
from __future__ import annotations

import argparse
import ctypes as C
from ctypes import wintypes as W
import json
import math
import os
import statistics
import sys
import time

MIB = 1024 ** 2
PDH_FMT_LARGE = 0x400
PDH_FMT_DOUBLE = 0x200
PDH_MORE_DATA = 0x800007D2
STILL_ACTIVE = 259


class Memory(C.Structure):
    _fields_ = [('size', W.DWORD), ('faults', W.DWORD)] + [
        (name, C.c_size_t) for name in ('peakWorkingSet', 'workingSet', 'peakPaged',
                                      'paged', 'peakNonPaged', 'nonPaged', 'pagefile',
                                      'peakPagefile', 'private')]


class CounterNumber(C.Union):
    _fields_ = [('large', C.c_int64), ('fraction', C.c_double)]


class CounterValue(C.Structure):
    _fields_ = [('status', W.DWORD), ('number', CounterNumber)]


class CounterItem(C.Structure):
    _fields_ = [('name', W.LPWSTR), ('value', CounterValue)]


def dedicated_bytes(rows, pid):
    """Sum only valid adapter instances belonging to this exact PID."""
    prefix = 'pid_' + str(pid) + '_'
    matched = [value if status in (0, 1) and value >= 0 else None
               for name, value, status in rows if name and name.lower().startswith(prefix)]
    return sum(matched) if matched and None not in matched else None


def bind(dll, name, result, *args):
    f = getattr(dll, name)
    f.argtypes, f.restype = args, result
    return f


def gpu_busy(rows, pid):
    """Return the busiest scheduled GPU engine for this PID on any adapter."""
    prefix = 'pid_' + str(pid) + '_'
    values = [(value, name.split('_engtype_')[-1]) for name, value, status in rows
              if name and name.lower().startswith(prefix) and status in (0, 1)
              and math.isfinite(value) and 0 <= value <= 100]
    return max(values, default=(None, None))


class GpuCounters:
    """Query one Windows GPU counter over its available process instances."""
    def __init__(self, engines=False):
        self.format = PDH_FMT_DOUBLE if engines else PDH_FMT_LARGE
        path = (r'\GPU Engine(*)\Utilization Percentage' if engines
                else r'\GPU Process Memory(*)\Dedicated Usage')
        self.query, self.counter = W.HANDLE(), W.HANDLE()
        pdh = C.WinDLL('pdh')
        open_query = bind(pdh, 'PdhOpenQueryW', W.DWORD, W.LPCWSTR, C.c_size_t, C.POINTER(W.HANDLE))
        add = bind(pdh, 'PdhAddEnglishCounterW', W.DWORD, W.HANDLE, W.LPCWSTR,
                   C.c_size_t, C.POINTER(W.HANDLE))
        self.close_query = bind(pdh, 'PdhCloseQuery', W.DWORD, W.HANDLE)
        self.collect = bind(pdh, 'PdhCollectQueryData', W.DWORD, W.HANDLE)
        self.array = bind(pdh, 'PdhGetFormattedCounterArrayW', W.DWORD, W.HANDLE, W.DWORD,
                          C.POINTER(W.DWORD), C.POINTER(W.DWORD), C.c_void_p)
        self.check(open_query(None, 0, C.byref(self.query)))
        try:
            self.check(add(self.query, path, 0, C.byref(self.counter)))
        except OSError:
            self.close()
            raise

    @staticmethod
    def check(code):
        if code:
            raise OSError(f'PDH 0x{code:08x}')

    def rows(self):
        self.check(self.collect(self.query))
        size, count = W.DWORD(), W.DWORD()
        args = self.counter, self.format, C.byref(size), C.byref(count)
        code = self.array(*args, None)
        if code != PDH_MORE_DATA:
            self.check(code)
            return []
        data = C.create_string_buffer(size.value)
        self.check(self.array(*args, data))
        items = C.cast(data, C.POINTER(CounterItem))
        field = 'fraction' if self.format == PDH_FMT_DOUBLE else 'large'
        return [(items[i].name, getattr(items[i].value.number, field), items[i].value.status)
                for i in range(count.value)]

    def close(self):
        self.close_query(self.query)


def checked(value):
    if not value:
        raise C.WinError(C.get_last_error())
    return value


def process_rows(pid, seconds, interval, engines=False):
    kernel = C.WinDLL('kernel32', use_last_error=True)
    opened = bind(kernel, 'OpenProcess', W.HANDLE, W.DWORD, W.BOOL, W.DWORD)
    closed = bind(kernel, 'CloseHandle', W.BOOL, W.HANDLE)
    memory = bind(kernel, 'K32GetProcessMemoryInfo', W.BOOL, W.HANDLE, C.POINTER(Memory), W.DWORD)
    times = bind(kernel, 'GetProcessTimes', W.BOOL, W.HANDLE, *([C.POINTER(C.c_uint64)] * 4))
    exit_code = bind(kernel, 'GetExitCodeProcess', W.BOOL, W.HANDLE, C.POINTER(W.DWORD))
    handle = checked(opened(0x1000, False, pid))  # PROCESS_QUERY_LIMITED_INFORMATION
    gpu = busy = None
    problem = None
    try:
        try:
            gpu = GpuCounters()
        except OSError as e:
            problem = str(e)
        if engines:
            try:
                busy = GpuCounters(engines=True)
            except OSError:
                pass
        start = time.perf_counter()
        step = 0
        while True:
            stamps = [C.c_uint64() for _ in range(4)]
            checked(times(handle, *(C.byref(t) for t in stamps)))
            # The exit time in stamps[1] means nothing while the process runs. Its exit code tells whether it does.
            code = W.DWORD()
            checked(exit_code(handle, C.byref(code)))
            if code.value != STILL_ACTIVE:
                raise OSError('process exited during the sample')
            m = Memory(size=C.sizeof(Memory))
            checked(memory(handle, C.byref(m), m.size))
            at = time.perf_counter()
            row = dict(at=time.time(), elapsed=at-start, cpu=(stamps[2].value+stamps[3].value)*1e-7,
                       private=m.private, workingSet=m.workingSet, dedicated=None)
            if gpu:
                try:
                    row['dedicated'] = dedicated_bytes(gpu.rows(), pid)
                    problem = None
                except OSError as e:
                    problem = str(e)
            if row['dedicated'] is None:
                row['gpuError'] = problem or 'no valid process instance'
            if busy:
                try:
                    row['busyPercent'], row['engine'] = gpu_busy(busy.rows(), pid)
                except OSError:
                    row['busyPercent'] = row['engine'] = None
            yield row
            if at - start >= seconds:
                return
            step = max(step + 1, math.ceil((time.perf_counter() - start) / interval))
            time.sleep(max(0., start + min(step * interval, seconds) - time.perf_counter()))
    finally:
        if gpu:
            gpu.close()
        if busy:
            busy.close()
        closed(handle)


def summarize(rows):
    """Report memory in MiB and CPU in equivalent fully occupied logical cores."""
    out = {'count': len(rows)}
    for field in ('private', 'workingSet', 'dedicated'):
        data = [r[field] / MIB for r in rows if r[field] is not None]
        if data:
            out[field] = dict(n=len(data), median=statistics.median(data), peak=max(data),
                              first=data[0], last=data[-1])
    if len(rows) > 1:
        span = rows[-1]['elapsed'] - rows[0]['elapsed']
        if span > 0:
            out['seconds'] = span
            out['cpuCores'] = (rows[-1]['cpu'] - rows[0]['cpu']) / span
    busy = [r['busyPercent'] for r in rows[1:] if r.get('busyPercent') is not None]
    if busy:
        out['busyPercent'] = dict(n=len(busy), median=statistics.median(busy), peak=max(busy))
    return out


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('pid', type=int)
    parser.add_argument('--seconds', default=20., type=float)
    parser.add_argument('--interval', default=.5, type=float)
    parser.add_argument('--engines', action='store_true')
    args = parser.parse_args(argv)
    if not (1 <= args.pid <= 2**32-1 and .5 <= args.seconds <= 600 and .25 <= args.interval <= 5):
        parser.error('expected PID > 0, 0.5–600 seconds and 0.25–5 second sampling interval')
    if os.name != 'nt':
        parser.error('process counters require Windows')
    try:
        rows = list(process_rows(args.pid, args.seconds, args.interval, args.engines))
    except OSError as e:
        print(e, file=sys.stderr)
        return 1
    print(json.dumps(dict(pid=args.pid, rows=rows, summary=summarize(rows)), allow_nan=False))
    return 0


if __name__ == '__main__':
    sys.exit(main())
