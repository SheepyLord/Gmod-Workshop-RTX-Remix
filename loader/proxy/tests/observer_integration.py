"""Exercise the real rundll32 observer against copied synthetic hosts; never run GMod."""
import argparse
from contextlib import contextmanager
import hashlib
import ctypes
from ctypes import wintypes
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess
import sys
import time

sys.path.insert(0, str(Path(__file__).resolve().parent))
from busy_computer import PATIENCE, keep_normal_priority, low_threads  # noqa: E402

kernel = ctypes.WinDLL('kernel32', use_last_error=True)
kernel.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
kernel.OpenProcess.restype = wintypes.HANDLE
kernel.CreateEventW.argtypes = [wintypes.LPVOID, wintypes.BOOL, wintypes.BOOL, wintypes.LPCWSTR]
kernel.CreateEventW.restype = wintypes.HANDLE
kernel.GetProcessTimes.argtypes = [wintypes.HANDLE] + [ctypes.POINTER(wintypes.FILETIME)] * 4
kernel.GetProcessTimes.restype = wintypes.BOOL
kernel.TerminateProcess.argtypes = [wintypes.HANDLE, wintypes.UINT]
kernel.TerminateProcess.restype = wintypes.BOOL
kernel.WaitForSingleObject.argtypes = [wintypes.HANDLE, wintypes.DWORD]
kernel.WaitForSingleObject.restype = wintypes.DWORD
kernel.CloseHandle.argtypes = [wintypes.HANDLE]
kernel.CloseHandle.restype = wintypes.BOOL
REFUSED = 0x4E4C0000  # loader/proxy/observer.cpp: a refusing observer exits with this plus its reason


@contextmanager
def evidence_gate(root):
    # The same per-root mutex the collector uses. Holding it fixes the order of the two real processes.
    key = str(root.resolve()).translate(str.maketrans("ABCDEFGHIJKLMNOPQRSTUVWXYZ", "abcdefghijklmnopqrstuvwxyz"))
    name = 'Local\\NativeLoader.Evidence.' + hashlib.sha256(key.encode('utf-8')).hexdigest()
    kernel.CreateMutexW.argtypes = [wintypes.LPVOID, wintypes.BOOL, wintypes.LPCWSTR]
    kernel.CreateMutexW.restype = wintypes.HANDLE
    kernel.ReleaseMutex.argtypes = [wintypes.HANDLE]
    h = kernel.CreateMutexW(None, False, name)
    assert h and kernel.WaitForSingleObject(h, PATIENCE * 1000) in (0, 128)
    try:
        yield
    finally:
        kernel.ReleaseMutex(h)
        kernel.CloseHandle(h)


def wait_for(predicate, timeout=PATIENCE):
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        try:
            result = predicate()
            if result:
                return result
        except (OSError, ValueError, KeyError):
            pass
        time.sleep(0.02)
    raise AssertionError('timed out waiting for observer fixture')


def write(root, path, text):
    target = root / path
    target.parent.mkdir(parents=True, exist_ok=True)
    target.write_text(text, encoding='utf-8')


def stopped_dump(image, pid, created):
    """Standard MINIDUMP_HEADER and its three identity/location streams, with no captured process memory."""
    born = created // 10_000_000 - 11_644_473_600
    reported = wait_for(lambda: int(time.time()) if int(time.time()) > born else None)
    data = bytearray(struct.pack('<6IQ', 0x504D444D, 0xA793, 3, 32, 0, reported, 0) + bytes(36))

    def append(value):
        offset = len(data)
        data.extend(value)
        return offset

    def module(path, base):
        name = str(path).encode('utf-16-le')
        record = bytearray(108)
        struct.pack_into('<QIIII', record, 0, base, 4096, 0, 0, append(struct.pack('<I', len(name)) + name))
        return record

    modules = struct.pack('<I', 2) + module(image, 0x10000) + module(image.with_name('fixture.dll'), 0x40000)
    exception = bytearray(168)
    struct.pack_into('<I', exception, 8, 0xC0000005)
    struct.pack_into('<Q', exception, 24, 0x403AB)
    streams = [(4, modules), (15, struct.pack('<6I', 24, 3, pid, born, 0, 0)), (6, exception)]
    for index, (kind, stream) in enumerate(streams):
        struct.pack_into('<III', data, 32 + 12 * index, kind, len(stream), append(stream))
    return data


def check_outside_image(root, dll, rundll, env):
    """Give the observer valid handles to its actual parent, the interpreter outside both game folders."""
    game = kernel.OpenProcess(0x100000 | 0x1000, True, os.getpid())  # SYNCHRONIZE | PROCESS_QUERY_LIMITED_INFORMATION
    assert game, ctypes.get_last_error()
    ready = kernel.CreateEventW(None, True, False, None)
    try:
        assert ready, ctypes.get_last_error()
        os.set_handle_inheritable(ready, True)
        times = [wintypes.FILETIME() for _ in range(4)]
        assert kernel.GetProcessTimes(game, *(ctypes.byref(stamp) for stamp in times)), ctypes.get_last_error()
        created = (times[0].dwHighDateTime << 32) | times[0].dwLowDateTime
        startup = subprocess.STARTUPINFO(lpAttributeList={'handle_list': [game, ready]})
        outside = subprocess.run([str(rundll), str(dll) + ',NativeLoaderObserve', str(game), str(ready),
                                  str(os.getpid()), str(created), str(created), '-'], env=env, cwd=root,
                                 startupinfo=startup, close_fds=True, timeout=PATIENCE)
        assert outside.returncode == REFUSED + 7, f'expected image path refusal, got {outside.returncode:#x}'
        assert kernel.WaitForSingleObject(ready, 0) == 258  # WAIT_TIMEOUT: never signalled ready
        assert not (root / 'native-loader').exists()
    finally:
        if ready:
            kernel.CloseHandle(ready)
        kernel.CloseHandle(game)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--host', type=Path, required=True)
    parser.add_argument('--proxy', type=Path, required=True)
    parser.add_argument('--scratch', type=Path, required=True)
    # ADR 0308: bin_win64 is the x86-64 branch's game (bin\win64\gmod.exe, started by the loader's winmm.dll);
    # game_root is the main branches' (gmod_win64.exe in the game folder, which loads bin\win64\launcher.dll,
    # whose WSOCK32.dll import is the loader's wsock32.dll). --host and --proxy are that layout's.
    parser.add_argument('--layout', choices=['bin_win64', 'game_root'], default='bin_win64')
    parser.add_argument('--launcher', type=Path, help='the launcher.dll stand-in (game_root)')
    parser.add_argument('--check-image-folders', action='store_true',
                        help='also check a renamed root executable and an observer parent outside the game')
    args = parser.parse_args()
    keep_normal_priority()
    assert args.layout == 'bin_win64' or args.launcher, '--layout game_root needs --launcher'
    main_layout = args.layout == 'game_root'
    assert not args.check_image_folders or main_layout, '--check-image-folders needs --layout game_root'
    proxy_name = 'wsock32.dll' if main_layout else 'winmm.dll'

    def install(root, other=False):
        """The game's executable and the loader's files of this layout in a new game folder: (host, the observer's DLL).

        The observer runs from winmm.dll on both layouts: in the main layout the forwarding wsock32.dll holds none of
        the loader and hands the start to winmm.dll beside it (ADR 0324).
        """
        (root / 'bin/win64').mkdir(parents=True)
        dll = root / 'bin/win64' / proxy_name
        if main_layout:
            host = root / 'gmod_win64.exe'
            shutil.copy2(args.launcher, root / 'bin/win64/launcher.dll')
        else:
            host = root / ('bin/win64/other.exe' if other else 'bin/win64/gmod.exe')
        shutil.copy2(args.host, host)
        shutil.copy2(args.proxy, dll)
        if main_layout:
            shutil.copy2(Path(args.proxy).with_name('winmm.dll'), root / 'bin/win64/winmm.dll')
        return host, root / 'bin/win64/winmm.dll'
    repo = Path(__file__).resolve().parents[3]
    scratch = args.scratch.resolve()
    assert scratch.is_relative_to(repo / 'out') and scratch != repo / 'out', scratch
    scratch.mkdir(parents=True, exist_ok=True)
    env = dict(os.environ, NATIVE_LOADER_EXIT_REPORT='quiet')
    env.pop('NATIVE_LOADER_DISABLE', None)
    wer = getattr(kernel, 'WerGetFlags', None) if hasattr(kernel, 'WerSetFlags') else None
    if wer:
        wer.argtypes = [wintypes.HANDLE, ctypes.POINTER(wintypes.DWORD)]
        wer.restype = ctypes.c_long
    # A host that set an unrelated flag before the loader ran (understood only by the synthetic main host): the
    # loader must keep it. Without the seed the host is as a game is: no flag was ever set for the process.
    seeded_env = dict(env, NL_TEST_SEED_WER='1') if wer and main_layout else None

    def check_flags(process, enabled, seeded):
        if not wer:
            return
        flags = wintypes.DWORD()
        result = wer(wintypes.HANDLE(int(process._handle)), ctypes.byref(flags)) & 0xFFFFFFFF
        if seeded:
            assert result == 0 and flags.value in ((0x190, 0x90) if enabled else (0x10,)), (hex(result), hex(flags.value))
        elif enabled:
            # The loader's switch was the first write of the process's flag word (Windows answers "not found" for
            # a word nobody wrote; the switch treated that as unreadable and skipped every real start).
            assert result == 0 and flags.value in (0x180, 0x80), (hex(result), hex(flags.value))
        else:
            assert result != 0 or not flags.value & 0x180, (hex(result), hex(flags.value))  # left as it was
    # No Remix automation/consent variable is set; this host has no runtime at all.
    rundll = Path(os.environ['SystemRoot']) / 'System32/rundll32.exe'

    # R19 (proxy F-06): in the observer's rundll32 every module that imports winmm.dll by name binds to
    # this proxy, already loaded, so its exports must reach System32's winmm there too. rundll32 calls
    # the forwarded timeGetTime; an empty forwarding slot would crash it.
    root = scratch / ('forwarding-' + str(time.time_ns()))
    (root / 'bin/win64').mkdir(parents=True)
    shutil.copy2(args.proxy, root / 'bin/win64' / proxy_name)
    # The observer is winmm.dll's on both layouts: the forwarding wsock32.dll holds none of the loader (ADR 0324).
    observer_dll = root / 'bin/win64/winmm.dll'
    if main_layout:
        shutil.copy2(Path(args.proxy).with_name('winmm.dll'), observer_dll)
    # A forwarded export that takes no argument: winmm's timeGetTime, wsock32's WSAGetLastError.
    forwarded = subprocess.run([str(rundll), str(root / 'bin/win64' / proxy_name) + (',WSAGetLastError' if main_layout else ',timeGetTime')],
                               env=env, timeout=PATIENCE)
    assert forwarded.returncode == 0, 'forwarded export in rundll32: exit %#x' % (forwarded.returncode & 0xFFFFFFFF)
    assert not (root / 'native-loader').exists()  # the observer host still runs no loader work
    if args.check_image_folders:
        check_outside_image(root, observer_dll, rundll, env)
        print('PASS observer refuses outside image path', flush=True)
    assert root.resolve().is_relative_to(scratch) and root.resolve() != scratch
    shutil.rmtree(root)
    print(f'PASS observer host forwards {proxy_name} exports', flush=True)
    # Terminate while the evidence worker is waiting, before the completed status/log report.
    early = scratch / ('early-wer-' + str(time.time_ns()))
    early_host, _ = install(early)
    write(early, 'native-loader/config.json', '{"schema":1,"diagnostics":{"memory_telemetry":"off"}}')
    with evidence_gate(early):
        child = subprocess.Popen([str(early_host), '--m4-hold', str(early / 'ready')], cwd=early, env=env)
        try:
            log = early / 'native-loader/logs/loader.log'
            wait_for(lambda: 'wer.early=WER ' in log.read_text(encoding='utf-8'))
            assert not (early / 'garrysmod/data/native-loader/status.json').exists()
        finally:
            child.kill()
            child.wait(timeout=PATIENCE)
    assert 'wer.early=WER ' in log.read_text(encoding='utf-8')
    assert early.resolve().parent == scratch
    shutil.rmtree(early)
    print('PASS WER outcome survives an early process exit', flush=True)
    cases = [
        ('clean', 0, '', 'clean'),
        ('clean-noise', 0, 'VK_ERROR_DEVICE_LOST (nonfatal)', 'clean'),
        ('oom', 0xC0000017, '', 'out_of_memory'),
        ('commit-limit', 0xC000012D, '', 'out_of_memory'),
        ('access', 0xC0000005, '', 'crash'),
        ('failfast', 0xC0000409, '', 'crash'),
        ('stack', 0xC00000FD, '', 'crash'),
        ('cpp', 0xE06D7363, '', 'crash'),
        ('device', 1, 'Exiting after GPU device loss', 'device_lost'),
        ('device-zero', 0, 'Exiting after GPU device loss', 'device_lost'),
        ('allocation', 1, 'Memory allocation failed', 'allocation_failed'),
        ('cs', 1, 'Exception on CS thread', 'cs_exception'),
        ('gpu-marker', 1, '', 'device_lost'),
        ('dump', 0, '', 'crash'),
        ('stopped-module', 0xC0000005, '', 'crash'),
        ('live-mdmp', 0xC0000005, '', 'crash'),
        ('sentry-mdmp', 0xC0000005, '', 'crash'),
        ('gpu-mdmp', 0xC0000005, '', 'crash'),
        ('handled', 8, '', 'out_of_memory'),
        ('fast-restart', 0xC0000005, '', 'crash'),
        ('oom-dump', 1, '', 'out_of_memory'),
        ('commit-sample', 1, '', 'likely_out_of_memory'),
    ]
    if args.check_image_folders:
        cases.append(('renamed-root', 0, '', 'clean'))
    for name, code, log, expected in cases:
        root = scratch / (name + '-测试-' + str(time.time_ns()))
        host, dll = install(root)
        if name == 'renamed-root':
            host = host.rename(root / 'garrysmod64.exe')
        write(root, 'native-loader/config.json', '{"schema":1,"diagnostics":{"memory_telemetry":"off"}}')
        # An export invoked manually has no inherited, identity-checked game handle: it is refused
        # (exit code 0x4E4C0000 + 2, "process id"). DllMain's rundll32 guard must leave the root
        # unchanged, even with loader configuration present.
        manual = subprocess.run([str(rundll), str(dll) + ',NativeLoaderObserve', '123', '124',
                                 str(os.getpid()), '123', '124', '-'], env=env, timeout=PATIENCE)
        assert manual.returncode == REFUSED + 2, hex(manual.returncode)
        assert not (root / 'native-loader/logs').exists()
        # The first case runs as a game does, with no flag set before the loader; the others with the seed.
        seeded = seeded_env is not None and name != 'clean'
        process = subprocess.Popen([str(host), '--m4-hold', str(root / 'ready')], cwd=root,
                                   env=seeded_env if seeded else env)
        observer = None
        try:
            wait_for(lambda: (root / 'ready').exists())
            check_flags(process, True, seeded)
            notes = (root / 'native-loader/logs/loader.log').read_text(encoding='utf-8')
            started = re.search(r'exit observer ready: pid=(\d+)', notes)
            assert started, notes  # a refused observer names its reason in this log
            pid = int(started.group(1))
            observer = kernel.OpenProcess(0x100000, False, pid)  # SYNCHRONIZE, pins the exact observer
            assert observer, ctypes.get_last_error()
            assert kernel.WaitForSingleObject(observer, 0) == 258  # alive while game is alive
            assert not list((root / 'native-loader/logs').glob('sessions/**/exit-report.json'))
            if name == 'clean':
                # A start, the end of a game and an update wait for threads of these two processes, so none may be one that
                # Windows leaves out while other programs use every processor. The memory worker lowers itself only while it
                # takes a later sample (telemetry.cpp), which the wait lets pass.
                commit = root / 'garrysmod/data/native-loader/memory.json'
                wait_for(lambda: commit.stat().st_size)  # its first sample is done
                low = {}

                def none_low():
                    low.update(game=low_threads(process.pid), observer=low_threads(pid))
                    return not any(low.values())
                try:
                    wait_for(none_low, 30)
                except AssertionError:
                    raise AssertionError(f'threads below normal priority in a game that runs: {low}') from None
            if log:
                write(root, 'rtx-remix/logs/remix-dxvk.log', log + '\n')
            if name == 'gpu-marker':
                write(root, 'rtx-remix/logs/last_gpu_crash.json', '{"event":"device_lost"}')
            if name == 'dump':
                write(root, 'rtx-remix/logs/.sentry-native/reports/fresh.dmp', 'synthetic dump')
            if name in ('stopped-module', 'live-mdmp', 'sentry-mdmp', 'gpu-mdmp', 'handled', 'fast-restart'):
                times = [wintypes.FILETIME() for _ in range(4)]
                assert kernel.GetProcessTimes(wintypes.HANDLE(int(process._handle)), *(ctypes.byref(t) for t in times))
                created = (times[0].dwHighDateTime << 32) | times[0].dwLowDateTime
                relative = {'live-mdmp': 'crashes/fault.mdmp',
                            'sentry-mdmp': 'rtx-remix/logs/.sentry-native/reports/fault.mdmp',
                            'gpu-mdmp': 'native-loader/logs/gpu/fixture/nested/fault.mdmp'}.get(name, 'crashes/fault.dmp')
                path = root / relative
                path.parent.mkdir(parents=True, exist_ok=True)
                path.write_bytes(stopped_dump(host, process.pid, created))
            if name == 'oom-dump':
                write(root, 'crashes/fresh.dmp', 'OUT OF MEMORY!')
            if name == 'commit-sample':
                status = json.loads((root / 'garrysmod/data/native-loader/status.json').read_text(encoding='utf-8'))
                token = status['session_token']
                commit = root / 'garrysmod/data/native-loader/memory.json'
                # The loader's own memory worker writes this file by replacement as it starts, then every ten
                # seconds (memory::kIntervalMs). Replace its first sample instead of racing it: wait for that sample,
                # then write ours, again while a replacement still holds the file (GitHub's runner met one).
                wait_for(lambda: token in commit.read_text(encoding='utf-8'))
                sample = json.dumps({
                    'schema': 1, 'session_token': token,
                    'time_utc': datetime.now(timezone.utc).isoformat(timespec='milliseconds').replace('+00:00', 'Z'),
                    'commit_total': 90 << 30, 'commit_limit': 90 << 30})
                wait_for(lambda: commit.write_text(sample, encoding='utf-8'))
            if name == 'fast-restart':
                with evidence_gate(root):
                    assert kernel.TerminateProcess(wintypes.HANDLE(int(process._handle)), code)
                    process.wait(timeout=PATIENCE)
                    write(root, 'native-loader/config.json', '{"schema":1,"enabled":false}')
                    subprocess.run([str(host), '--m4-probe', str(root / 'second.json')], cwd=root, env=env,
                                   timeout=PATIENCE, check=True, capture_output=True)
                    new_log = root / 'native-loader/logs/loader.log'
                    second = json.loads((root / 'second.json').read_text(encoding='utf-8'))
                    assert f"process_id={second['process_id']}\n" in new_log.read_text(encoding='utf-8')
                    assert (new_log.with_suffix('.log.1')).exists()
            else:
                assert kernel.TerminateProcess(wintypes.HANDLE(int(process._handle)), code)
                process.wait(timeout=PATIENCE)
            assert kernel.WaitForSingleObject(observer, PATIENCE * 1000) == 0, 'quiet observer did not exit'
            marker = json.loads((root / 'native-loader/logs/session-start.json').read_text(encoding='utf-8'))
            end = marker['end']
            assert end['exit_code'] == code and end['previous_session']['reason'] == expected, end
            assert end['process_id'] == process.pid and end['dialog_suppressed'] is True
            assert end['exit_filetime'] >= end['start_filetime']
            reports = list((root / 'native-loader/logs').glob('sessions/**/exit-report.json'))
            if expected == 'clean':
                assert not reports and end['abnormal'] is False
            else:
                assert len(reports) == 1 and end['abnormal'] is True
                assert json.loads(reports[0].read_text(encoding='utf-8')) == end
                recorded = (root / 'native-loader/logs/loader.log').read_text(encoding='utf-8')
                assert recorded.startswith('native_loader_version=')
                if name == 'fast-restart':
                    assert 'exit_observer.stopped=' not in recorded
                    rotated = (root / 'native-loader/logs/loader.log.1').read_text(encoding='utf-8')
                    assert 'exit_observer.stopped=fixture.dll+0x3AB' in rotated
                elif name in ('live-mdmp', 'sentry-mdmp', 'gpu-mdmp'):
                    assert 'exit_observer.stopped=fixture.dll+0x3AB' in recorded
                    # GPU keeps bounded supporting files of any extension; crashes and Sentry omit mdmp.
                    assert bool(list(reports[0].parent.rglob('*.mdmp'))) == (name == 'gpu-mdmp')
                    assert (root / relative).is_file()
                elif name == 'handled':
                    assert 'exit_observer.stopped=unavailable' in recorded
                elif name == 'stopped-module':
                    assert 'exit_observer.stopped=fixture.dll+0x3AB' in recorded, recorded
                elif name == 'dump':
                    assert 'exit_observer.stopped=unavailable' in recorded
            print('PASS', name, hex(code), expected, flush=True)
        finally:
            if process.poll() is None:
                process.terminate()
                process.wait(timeout=PATIENCE)
            if observer:
                kernel.WaitForSingleObject(observer, PATIENCE * 1000)
                kernel.CloseHandle(observer)
        # Keep failed cases for diagnosis; remove only this verified in-workspace generated root.
        assert root.resolve().is_relative_to(scratch) and root.resolve() != scratch
        shutil.rmtree(root)

    ran = len(cases) + 1 + int(args.check_image_folders)  # exit cases, forwarding and the outside image
    for policy in ('config', 'environment', 'disable-file', 'command', 'off', 'non-game', 'chromium'):
        if main_layout and policy == 'non-game':
            continue  # there, whatever calls this folder's LauncherMain is the game: its name does not decide
        root = scratch / (policy + '-' + str(time.time_ns()))
        host, _ = install(root, other=policy == 'non-game')
        write(root, 'native-loader/config.json', json.dumps({'schema': 1, 'enabled': policy != 'config'}))
        # 'config' (a loader switched off) and 'off' (an enabled start without the observer) run unseeded, as a
        # game does: the first leaves the flag word unwritten, the second writes it.
        seeded = seeded_env is not None and policy not in ('config', 'off')
        child_env = dict(seeded_env if seeded else env)
        if policy == 'environment':
            child_env['NATIVE_LOADER_DISABLE'] = '1'
        if policy == 'off':
            child_env['NATIVE_LOADER_EXIT_REPORT'] = 'off'
        if policy == 'disable-file':
            write(root, 'native-loader/disable', '')
        arguments = ['--m4-hold', str(root / 'ready')]
        if policy == 'command':
            arguments.append('-nonativeloader')
        if policy == 'chromium':
            arguments.append('--type=renderer')
        process = subprocess.Popen([str(host), *arguments], cwd=root, env=child_env)
        try:
            wait_for(lambda: (root / 'ready').exists())
            check_flags(process, policy == 'off', seeded)  # observer off still permits the bootstrap
        finally:
            process.terminate()
            process.wait(timeout=PATIENCE)
        notes = root / 'native-loader/logs/loader.log'
        assert not notes.exists() or not re.search(r'exit observer (?:ready|not ready|refused)', notes.read_text(encoding='utf-8'))
        assert not list((root / 'native-loader/logs').glob('sessions/**/exit-report.json'))
        assert root.resolve().is_relative_to(scratch) and root.resolve() != scratch
        shutil.rmtree(root)
        print('PASS observer disabled:', policy, flush=True)
        ran += 1
    print(f'PASS observer integration: {ran} synthetic cases')
    return 0


if __name__ == '__main__':
    raise SystemExit(main())
