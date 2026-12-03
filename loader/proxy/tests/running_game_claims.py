"""Two synthetic launcher-route games. Restrict only our held child's process DACL and inspect real deployment decisions."""
import argparse
import ctypes as c
from ctypes import wintypes as w
from contextlib import contextmanager, nullcontext
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time


def function(dll, name, result, *arguments):
    fn = getattr(dll, name)
    fn.argtypes, fn.restype = arguments, result
    return fn


kernel = c.WinDLL('kernel32', use_last_error=True)
security = c.WinDLL('advapi32', use_last_error=True)
open_mapping = function(kernel, 'OpenFileMappingW', w.HANDLE, w.DWORD, w.BOOL, w.LPCWSTR)
close = function(kernel, 'CloseHandle', w.BOOL, w.HANDLE)


def check(ok):
    if not ok:
        raise c.WinError(c.get_last_error())


def identity(child):
    times = [c.c_uint64() for _ in range(4)]
    get_times = function(kernel, 'GetProcessTimes', w.BOOL, w.HANDLE, *([c.POINTER(c.c_uint64)] * 4))
    check(get_times(child._handle, *(c.byref(t) for t in times)))
    return f'Local\\GModNativeLoader.Game.1.{child.pid}.{times[0].value}'


def restrict_child(child):
    # An empty DACL denies fresh opens. The parent retains its original handle to reap this child.
    sd = w.LPVOID()
    convert = function(security, 'ConvertStringSecurityDescriptorToSecurityDescriptorW', w.BOOL,
                       w.LPCWSTR, w.DWORD, c.POINTER(w.LPVOID), w.LPVOID)
    check(convert('D:P', 1, c.byref(sd), None))
    try:
        apply = function(security, 'SetKernelObjectSecurity', w.BOOL, w.HANDLE, w.DWORD, w.LPVOID)
        check(apply(child._handle, 4, sd))
    finally:
        function(kernel, 'LocalFree', w.LPVOID, w.LPVOID)(sd)
    opened = function(kernel, 'OpenProcess', w.HANDLE, w.DWORD, w.BOOL, w.DWORD)(0x1000, False, child.pid)
    if opened:
        close(opened)
        raise AssertionError('fixture must deny a new limited process query')
    assert c.get_last_error() == 5


@contextmanager
def spoofed_claim(name, root):
    # Same account and correct PID, birth time and bytes. The mutex owner is the test, not the game.
    data = str(root).encode('utf-16-le')
    mapping = function(kernel, 'CreateFileMappingW', w.HANDLE, w.HANDLE, w.LPVOID, w.DWORD, w.DWORD, w.DWORD, w.LPCWSTR)(
        w.HANDLE(-1), None, 4, 0, 65536, name)
    check(mapping)
    try:
        view = function(kernel, 'MapViewOfFile', w.LPVOID, w.HANDLE, w.DWORD, w.DWORD, w.DWORD, c.c_size_t)(
            mapping, 2, 0, 0, 65536)
        check(view)
        try:
            c.memmove(view, data, len(data))
        finally:
            function(kernel, 'UnmapViewOfFile', w.BOOL, w.LPVOID)(view)
        mutex = function(kernel, 'CreateMutexW', w.HANDLE, w.LPVOID, w.BOOL, w.LPCWSTR)(
            None, True, name + '.' + hashlib.sha256(data).hexdigest())
        check(mutex)
        try:
            yield
        finally:
            close(mutex)
    finally:
        close(mapping)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ('host', 'proxy', 'launcher', 'scratch'):
        parser.add_argument('--' + arg, type=Path, required=True)
    args = parser.parse_args()
    assert args.scratch.resolve().is_relative_to(Path(__file__).resolve().parents[3] / 'out')
    args.scratch.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ, NATIVE_LOADER_EXIT_REPORT='off', NATIVE_LOADER_LOADING_WINDOW='off')
    env.pop('NATIVE_LOADER_DISABLE', None)
    with tempfile.TemporaryDirectory(dir=args.scratch) as tmp:
        a, b = [Path(tmp) / name for name in ('first', 'second')]
        exe = f'nl-claim-{os.getpid()}.exe'  # the test's denied process cannot impede other workers' games
        for root in (a, b):
            folder = root / 'bin/win64'
            folder.mkdir(parents=True)
            shutil.copy2(args.host, root / exe)
            shutil.copy2(args.proxy, folder / 'wsock32.dll')
            shutil.copy2(args.launcher, folder / 'launcher.dll')
            (root / 'native-loader').mkdir()
            (root / 'garrysmod').mkdir()
            (root / 'native-loader/config.json').write_text(
                '{"schema":1,"allow":{"subscribed_content":false},"diagnostics":{"memory_telemetry":"off"}}', encoding='utf-8')

        @contextmanager
        def hold(*extra):
            ready = a / 'ready'
            ready.unlink(missing_ok=True)
            child = subprocess.Popen([a / exe, '--m4-hold', ready, *extra], cwd=a, env=env,
                                     creationflags=subprocess.CREATE_NO_WINDOW)
            try:
                deadline = time.monotonic() + 20
                while not ready.exists():
                    assert child.poll() is None and time.monotonic() < deadline, 'synthetic game did not reach its entry'
                    time.sleep(0.02)
                name = identity(child)
                restrict_child(child)
                yield child.pid, name
            finally:
                child.kill()
                child.wait(timeout=10)

        def deploy(root):
            subprocess.run([root / exe, root / 'entry', root / 'native-loader/logs/loader.log'], cwd=root, env=env,
                           creationflags=subprocess.CREATE_NO_WINDOW, timeout=30, check=True)
            return json.loads((root / 'garrysmod/data/native-loader/status.json').read_bytes())['deployment']

        with hold() as (pid, name):
            result = deploy(b)
            assert result['blocked_by'] == 'none' and result['outcome'] == 'unchanged', result
            result = deploy(a)
            assert result['blocked_by'] == 'running_game' and str(pid) in result['reason'], result
            handle = open_mapping(4, False, name)
            check(handle)
            close(handle)
        assert not open_mapping(4, False, name), 'killed process left a claim'
        assert deploy(a)['blocked_by'] == 'none'
        with hold('-nonativeloader') as (pid, name):
            for spoof in (False, True):
                with spoofed_claim(name, a) if spoof else nullcontext():
                    result = deploy(b)
                    assert result['blocked_by'] == 'running_game' and str(pid) in result['reason'], result
                    assert 'no readable image path or verifiable live loader claim' in result['reason'], result
    print('PASS two roots, one root, killed publisher, unreadable legacy/vanilla identity and wrong kernel owner')


if __name__ == '__main__':
    main()
