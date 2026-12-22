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
import struct
import subprocess
import sys
import tempfile
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))
from busy_computer import PATIENCE, keep_normal_priority  # noqa: E402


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


class LUID(c.Structure):
    _fields_ = [('low', w.DWORD), ('high', w.LONG)]


class LUID_AND_ATTRIBUTES(c.Structure):
    _fields_ = [('luid', LUID), ('attributes', w.DWORD)]


class TOKEN_PRIVILEGES(c.Structure):
    _fields_ = [('count', w.DWORD), ('privileges', LUID_AND_ATTRIBUTES * 1)]


SE_PRIVILEGE_ENABLED = 0x2


def own_token(access):
    token = w.HANDLE()
    check(function(security, 'OpenProcessToken', w.BOOL, w.HANDLE, w.DWORD, c.POINTER(w.HANDLE))(
        function(kernel, 'GetCurrentProcess', w.HANDLE)(), access, c.byref(token)))
    return token


def token_state():
    """This process's elevation and the names of its enabled privileges, for the log."""
    token = own_token(0x8)  # TOKEN_QUERY
    try:
        info = function(security, 'GetTokenInformation', w.BOOL, w.HANDLE, c.c_int, w.LPVOID, w.DWORD, c.POINTER(w.DWORD))
        elevated, size = w.DWORD(), w.DWORD()
        check(info(token, 20, c.byref(elevated), 4, c.byref(size)))  # TokenElevation
        info(token, 3, None, 0, c.byref(size))  # TokenPrivileges: size only
        data = c.create_string_buffer(size.value)
        check(info(token, 3, data, size.value, c.byref(size)))
        count = w.DWORD.from_buffer(data).value
        rows = (LUID_AND_ATTRIBUTES * count).from_buffer(data, 4)
        lookup = function(security, 'LookupPrivilegeNameW', w.BOOL, w.LPCWSTR, c.POINTER(LUID), w.LPWSTR,
                          c.POINTER(w.DWORD))
        enabled = []
        for row in rows:
            if row.attributes & SE_PRIVILEGE_ENABLED:
                name, length = c.create_unicode_buffer(64), w.DWORD(64)
                enabled.append(name.value if lookup(None, c.byref(row.luid), name, c.byref(length)) else '?')
        return bool(elevated.value), sorted(enabled)
    finally:
        close(token)


def drop_debug_privilege(name='SeDebugPrivilege'):
    """SeDebugPrivilege, when enabled, opens any process whatever its DACL. An elevated player's token holds it
    disabled and the loader never enables it, so the test and every process it starts run with it disabled, as that
    player's game and loader do. Disabling a privilege of one's own token needs no privilege."""
    elevated, before = token_state()
    luid = LUID()
    if not function(security, 'LookupPrivilegeValueW', w.BOOL, w.LPCWSTR, w.LPCWSTR, c.POINTER(LUID))(
            None, name, c.byref(luid)):
        raise c.WinError(c.get_last_error())
    if name in before:
        token = own_token(0x20 | 0x8)  # TOKEN_ADJUST_PRIVILEGES | TOKEN_QUERY
        try:
            state = TOKEN_PRIVILEGES(1, (LUID_AND_ATTRIBUTES * 1)(LUID_AND_ATTRIBUTES(luid, 0)))
            c.set_last_error(0)
            check(function(security, 'AdjustTokenPrivileges', w.BOOL, w.HANDLE, w.BOOL, c.POINTER(TOKEN_PRIVILEGES),
                           w.DWORD, w.LPVOID, w.LPVOID)(token, False, c.byref(state), 0, None, None))
            assert c.get_last_error() == 0, name + ' could not be disabled'
        finally:
            close(token)
    _, after = token_state()
    assert name not in after, after
    print(f'token: elevated={"yes" if elevated else "no"}, {name} '
          f'{"was enabled, disabled for this test and the processes it starts" if name in before else "not enabled"}',
          flush=True)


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
        elevated, enabled = token_state()
        raise AssertionError('fixture must deny a new limited process query (elevated=%s, enabled privileges: %s)'
                             % (elevated, ', '.join(enabled) or 'none'))
    assert c.get_last_error() == 5


@contextmanager
def spoofed_claim(name, root):
    # Same account and correct PID, birth time and bytes in the claim's own form (a header without a folder identity,
    # then the root). The mutex owner is the test, not the game.
    data = struct.pack('<IIQ16sQ', 0x43474C4E, 0, 0, bytes(16), 0) + (str(root) + '\0').encode('utf-16-le')
    size = 40 + 32768 * 2
    mapping = function(kernel, 'CreateFileMappingW', w.HANDLE, w.HANDLE, w.LPVOID, w.DWORD, w.DWORD, w.DWORD, w.LPCWSTR)(
        w.HANDLE(-1), None, 4, 0, size, name)
    check(mapping)
    try:
        view = function(kernel, 'MapViewOfFile', w.LPVOID, w.HANDLE, w.DWORD, w.DWORD, w.DWORD, c.c_size_t)(
            mapping, 2, 0, 0, size)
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


@contextmanager
def junction(link, target):
    subprocess.run(['cmd', '/c', 'mklink', '/J', str(link), str(target)], check=True, capture_output=True)
    try:
        yield link
    finally:
        os.rmdir(link)  # the junction only, never its target


@contextmanager
def subst_drive(target):
    # A drive letter of this logon session for the same folder, removed afterwards.
    used = c.windll.kernel32.GetLogicalDrives()
    letter = next((chr(ord('A') + i) for i in range(25, 7, -1) if not used & (1 << i)), None)
    assert letter, 'no free drive letter for the subst case'
    subprocess.run(['subst', letter + ':', str(target)], check=True, capture_output=True)
    try:
        yield Path(letter + ':\\')
    finally:
        subprocess.run(['subst', letter + ':', '/d'], check=False, capture_output=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ('host', 'proxy', 'launcher', 'scratch'):
        parser.add_argument('--' + arg, type=Path, required=True)
    args = parser.parse_args()
    keep_normal_priority()
    drop_debug_privilege()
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
            # The forwarding wsock32.dll hands the start to the loader's winmm.dll beside it (ADR 0324).
            shutil.copy2(Path(args.proxy).with_name('winmm.dll'), folder / 'winmm.dll')
            shutil.copy2(args.launcher, folder / 'launcher.dll')
            (root / 'native-loader').mkdir()
            (root / 'garrysmod').mkdir()
            (root / 'native-loader/config.json').write_text(
                '{"schema":1,"allow":{"subscribed_content":false},"diagnostics":{"memory_telemetry":"off"}}', encoding='utf-8')

        @contextmanager
        def hold(*extra, root=a, restrict=True):
            ready = a / 'ready'
            ready.unlink(missing_ok=True)
            child = subprocess.Popen([root / exe, '--m4-hold', ready, *extra], cwd=root, env=env,
                                     creationflags=subprocess.CREATE_NO_WINDOW)
            try:
                deadline = time.monotonic() + PATIENCE
                while not ready.exists():
                    assert child.poll() is None and time.monotonic() < deadline, 'synthetic game did not reach its entry'
                    time.sleep(0.02)
                name = identity(child)
                if restrict:
                    restrict_child(child)
                yield child.pid, name
            finally:
                child.kill()
                child.wait(timeout=PATIENCE)

        def deploy(root):
            subprocess.run([root / exe, root / 'entry', root / 'native-loader/logs/loader.log'], cwd=root, env=env,
                           creationflags=subprocess.CREATE_NO_WINDOW, timeout=PATIENCE, check=True)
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
                    assert 'no readable image path or a live loader claim that identifies its folder' in result['reason'], result
        # I-1: one install under another spelling (a junction, a subst drive) is this install. An unreadable game's
        # claim and a readable game's image both identify it by the folder's identity, not its text.
        def blocked(result, pid):
            assert result['blocked_by'] == 'running_game' and str(pid) in result['reason'], result
            assert 'running from this folder' in result['reason'], result

        with junction(Path(tmp) / 'link', a) as link:
            for restrict in (True, False):
                with hold(root=link, restrict=restrict) as (pid, _):
                    blocked(deploy(a), pid)
                    assert deploy(b)['blocked_by'] == 'none'
                with hold(restrict=restrict) as (pid, _):
                    blocked(deploy(link), pid)
        with subst_drive(a) as drive:
            with hold(root=drive) as (pid, _):
                blocked(deploy(a), pid)
                assert deploy(b)['blocked_by'] == 'none'
            with hold() as (pid, _):
                blocked(deploy(drive), pid)
    print('PASS two roots, one root under a junction and a subst drive, killed publisher, unreadable legacy/vanilla '
          'identity and wrong kernel owner')


if __name__ == '__main__':
    main()
