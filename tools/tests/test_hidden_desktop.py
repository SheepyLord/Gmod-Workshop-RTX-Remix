"""Tests for lib/hidden_desktop.py: the launcher the gate and every CTest run through (hidden_desktop.py.md).

Safe on the screen's desktop: the one window these tests make is created by a probe only after it has checked that
it is not on the screen's desktop (nor on the test's), and the fallback and opt-out cases start probes that open no
window at all.
"""
import ctypes
import os
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

LAUNCHER = Path(__file__).resolve().parents[1] / 'lib' / 'hidden_desktop.py'
SCRATCH = Path(__file__).resolve().parents[2] / 'out' / 'tmp'  # AGENTS.md rule 9, whatever TEMP says
SCRATCH.mkdir(parents=True, exist_ok=True)
DESKTOP = 'nl-hidden-tests-unit'   # not the gate's own desktop, so the gate's run does not count as nested
UNAVAILABLE = 125
WINDOWS = os.name == 'nt'
# Every process the tests start has a console without a window: from a shell without a console, a console
# program started the ordinary way would open a console window on the screen.
NO_WINDOW = 0x08000000 if WINDOWS else 0

PROBE = r'''
import ctypes, os, subprocess, sys, time
from ctypes import wintypes
user32 = ctypes.WinDLL('user32', use_last_error=True)
kernel32 = ctypes.WinDLL('kernel32', use_last_error=True)
user32.GetThreadDesktop.restype = wintypes.HANDLE
user32.GetUserObjectInformationW.argtypes = [wintypes.HANDLE, ctypes.c_int, ctypes.c_void_p, wintypes.DWORD,
                                             ctypes.POINTER(wintypes.DWORD)]
user32.CreateWindowExW.restype = wintypes.HWND
user32.CreateWindowExW.argtypes = [wintypes.DWORD, wintypes.LPCWSTR, wintypes.LPCWSTR, wintypes.DWORD, ctypes.c_int,
                                   ctypes.c_int, ctypes.c_int, ctypes.c_int, wintypes.HWND, wintypes.HMENU,
                                   wintypes.HINSTANCE, ctypes.c_void_p]
kernel32.ExitProcess.argtypes = [wintypes.UINT]

def desktop():
    buffer = ctypes.create_unicode_buffer(256)
    needed = wintypes.DWORD()
    user32.GetUserObjectInformationW(user32.GetThreadDesktop(kernel32.GetCurrentThreadId()), 2, buffer,
                                     ctypes.sizeof(buffer), ctypes.byref(needed))
    return buffer.value

mode = sys.argv[1]
if mode == 'desktop':
    print(desktop(), flush=True)
elif mode == 'env':
    print(os.environ.get('NL_HIDDEN_DESKTOP', '<none>'), flush=True)
elif mode == 'exit':
    sys.stdout.write('to stdout\n'); sys.stdout.flush()
    sys.stderr.write('to stderr\n'); sys.stderr.flush()
    kernel32.ExitProcess(int(sys.argv[2], 0))
elif mode == 'window':
    name = desktop()
    if name.lower() in ('default', sys.argv[2].lower()):
        print('refused', flush=True)  # never open a window where a person could see it
        sys.exit(3)
    hwnd = user32.CreateWindowExW(0, 'STATIC', 'hidden desktop probe', 0x10CF0000, 10, 10, 200, 100,
                                  None, None, None, None)  # WS_OVERLAPPEDWINDOW | WS_VISIBLE
    print(name, int(hwnd or 0), os.getpid(), flush=True)
    sys.stdin.readline()
    user32.DestroyWindow(hwnd)
elif mode == 'chain':
    # A console program that starts a console program the ordinary way, both running for a while.
    grandchild = subprocess.Popen([sys.executable, '-c', 'import time; print("grandchild", flush=True); time.sleep(3)'])
    print('started', os.getpid(), grandchild.pid, flush=True)
    sys.exit(grandchild.wait())
elif mode == 'spawn':
    child = subprocess.Popen([sys.executable, '-c', 'import time; time.sleep(120)'])
    print(os.getpid(), child.pid, flush=True)
    time.sleep(120)
elif mode == 'nested':
    sys.exit(subprocess.call([sys.executable, '-I', '-B', sys.argv[2], '--desktop', sys.argv[3], '--',
                              sys.executable, sys.argv[0], 'desktop']))
elif mode == 'console':
    # The launcher with a console as its output: open this process's (windowless) console, run it, read it back.
    GENERIC_RW, SHARE_RW, OPEN_EXISTING = 0xC0000000, 3, 3
    kernel32.CreateFileW.restype = wintypes.HANDLE
    kernel32.CreateFileW.argtypes = [wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, ctypes.c_void_p,
                                     wintypes.DWORD, wintypes.DWORD, wintypes.HANDLE]
    out = kernel32.CreateFileW('CONOUT$', GENERIC_RW, SHARE_RW, None, OPEN_EXISTING, 0, None)
    import msvcrt
    fd = msvcrt.open_osfhandle(out, 0)
    code = subprocess.call([sys.executable, '-I', '-B', sys.argv[2], '--require', '--desktop', sys.argv[3], '--',
                            sys.executable, sys.argv[0], 'exit', '0'], stdout=fd, stderr=fd,
                           stdin=subprocess.DEVNULL)
    text = ctypes.create_unicode_buffer(80 * 50)
    read = wintypes.DWORD()
    kernel32.ReadConsoleOutputCharacterW.argtypes = [wintypes.HANDLE, wintypes.LPWSTR, wintypes.DWORD,
                                                     wintypes.DWORD, ctypes.POINTER(wintypes.DWORD)]
    kernel32.ReadConsoleOutputCharacterW(out, text, 80 * 50, 0, ctypes.byref(read))
    print(code, ' '.join(text.value[:read.value].split()), flush=True)
'''


def clean_environment(**extra):
    environment = {k: v for k, v in os.environ.items() if k not in ('NL_HIDDEN_DESKTOP', 'NL_TESTS_VISIBLE_DESKTOP')}
    environment.update(extra)
    return environment


def own_desktop():
    from ctypes import wintypes
    user32 = ctypes.WinDLL('user32')
    kernel32 = ctypes.WinDLL('kernel32')
    user32.GetThreadDesktop.restype = wintypes.HANDLE
    user32.GetUserObjectInformationW.argtypes = [wintypes.HANDLE, ctypes.c_int, ctypes.c_void_p, wintypes.DWORD,
                                                 ctypes.POINTER(wintypes.DWORD)]
    buffer = ctypes.create_unicode_buffer(256)
    needed = wintypes.DWORD()
    user32.GetUserObjectInformationW(user32.GetThreadDesktop(kernel32.GetCurrentThreadId()), 2, buffer,
                                     ctypes.sizeof(buffer), ctypes.byref(needed))
    return buffer.value


def input_desktop_windows():
    """Top-level windows of the desktop that receives input, or None when this process may not see it."""
    from ctypes import wintypes
    user32 = ctypes.WinDLL('user32')
    user32.OpenInputDesktop.restype = wintypes.HANDLE
    user32.OpenInputDesktop.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
    user32.CloseDesktop.argtypes = [wintypes.HANDLE]
    callback_type = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    user32.EnumDesktopWindows.argtypes = [wintypes.HANDLE, callback_type, wintypes.LPARAM]
    desktop = user32.OpenInputDesktop(0, False, 0x0040)  # DESKTOP_ENUMERATE
    if not desktop:
        return None
    found = set()
    try:
        callback = callback_type(lambda hwnd, _: found.add(int(hwnd or 0)) or True)
        if not user32.EnumDesktopWindows(desktop, callback, 0):
            return None
    finally:
        user32.CloseDesktop(desktop)
    return found


def own_desktop_windows():
    """{hwnd: class name} of the top-level windows of this thread's desktop (EnumWindows)."""
    from ctypes import wintypes
    user32 = ctypes.WinDLL('user32')
    callback_type = ctypes.WINFUNCTYPE(wintypes.BOOL, wintypes.HWND, wintypes.LPARAM)
    user32.EnumWindows.argtypes = [callback_type, wintypes.LPARAM]
    user32.GetClassNameW.argtypes = [wintypes.HWND, wintypes.LPWSTR, ctypes.c_int]
    found = {}

    def visit(hwnd, _):
        name = ctypes.create_unicode_buffer(256)
        user32.GetClassNameW(hwnd, name, 256)
        found[int(hwnd or 0)] = name.value
        return True
    user32.EnumWindows(callback_type(visit), 0)
    return found


def window_process(hwnd):
    from ctypes import wintypes
    user32 = ctypes.WinDLL('user32')
    user32.GetWindowThreadProcessId.argtypes = [wintypes.HWND, ctypes.POINTER(wintypes.DWORD)]
    pid = wintypes.DWORD()
    user32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
    return pid.value


def process_ended(pid, timeout):
    from ctypes import wintypes
    kernel32 = ctypes.WinDLL('kernel32')
    kernel32.OpenProcess.restype = wintypes.HANDLE
    kernel32.OpenProcess.argtypes = [wintypes.DWORD, wintypes.BOOL, wintypes.DWORD]
    kernel32.WaitForSingleObject.argtypes = [wintypes.HANDLE, wintypes.DWORD]
    kernel32.CloseHandle.argtypes = [wintypes.HANDLE]
    handle = kernel32.OpenProcess(0x00100000, False, pid)  # SYNCHRONIZE
    if not handle:
        return True  # gone already
    try:
        return kernel32.WaitForSingleObject(handle, int(timeout * 1000)) == 0
    finally:
        kernel32.CloseHandle(handle)


@unittest.skipUnless(WINDOWS, 'Windows desktops')
class HiddenDesktopTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.folder = tempfile.TemporaryDirectory(dir=SCRATCH)
        cls.probe = str(Path(cls.folder.name) / 'probe.py')
        Path(cls.probe).write_text(PROBE, encoding='utf-8')
        # Where no hidden desktop can be made (a session without one), the hidden cases are skipped, not failed.
        probe = cls.launch(['--require'], 'desktop')
        cls.available = probe.returncode != UNAVAILABLE
        cls.reason = probe.stderr.strip()

    @classmethod
    def tearDownClass(cls):
        cls.folder.cleanup()

    @classmethod
    def command(cls, options, *probe_args, desktop=DESKTOP):
        return [sys.executable, '-I', '-B', str(LAUNCHER), '--desktop', desktop, *options, '--',
                sys.executable, cls.probe, *probe_args]

    @classmethod
    def launch(cls, options, *probe_args, environment=None, desktop=DESKTOP, timeout=60):
        return subprocess.run(cls.command(options, *probe_args, desktop=desktop), capture_output=True, text=True,
                              env=environment or clean_environment(), timeout=timeout, stdin=subprocess.DEVNULL,
                              creationflags=NO_WINDOW)

    def need_hidden(self):
        if not self.available:
            self.skipTest('no hidden desktop here: ' + self.reason)

    def test_streams_and_exit_codes_pass_through(self):
        self.need_hidden()
        for code in (0, 7, 0xC0000005):
            with self.subTest(code=hex(code)):
                result = self.launch(['--require'], 'exit', str(code))
                self.assertEqual(result.returncode & 0xFFFFFFFF, code)
                self.assertEqual(result.stdout, 'to stdout\n')
                self.assertEqual(result.stderr, 'to stderr\n')

    def test_a_crash_code_is_a_failure_for_powershell(self):
        self.need_hidden()
        script = '& "%s" -I -B "%s" --desktop %s --require -- "%s" "%s" exit 0xC0000005; exit [int]($LASTEXITCODE -ne 0)' % (
            sys.executable, LAUNCHER, DESKTOP, sys.executable, self.probe)
        result = subprocess.run(['powershell', '-NoProfile', '-NonInteractive', '-Command', script],
                                capture_output=True, text=True, env=clean_environment(), timeout=60,
                                stdin=subprocess.DEVNULL, creationflags=NO_WINDOW)
        self.assertEqual(result.returncode, 1, result.stderr)

    def test_the_command_runs_on_another_desktop_and_its_window_is_not_on_the_screen(self):
        self.need_hidden()
        ours = own_desktop()
        process = subprocess.Popen(self.command(['--require'], 'window', ours), stdin=subprocess.PIPE,
                                   stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=clean_environment(),
                                   creationflags=NO_WINDOW)
        try:
            line = process.stdout.readline().split()
            self.assertEqual(len(line), 3, line)
            name, hwnd, pid = line[0], int(line[1]), int(line[2])
            self.assertEqual(name, DESKTOP)
            self.assertNotEqual(name.lower(), ours.lower())
            self.assertTrue(hwnd, 'the probe could not create its window')
            windows = input_desktop_windows()
            if windows is not None:
                self.assertNotIn(hwnd, windows)
            process.stdin.write('\n')
            process.stdin.flush()
            self.assertEqual(process.wait(30), 0)
        finally:
            if process.poll() is None:
                process.kill()
                process.wait()
            for stream in (process.stdin, process.stdout, process.stderr):
                stream.close()

    def test_console_programs_open_no_window_on_this_desktop(self):
        # Measured on 2026-12-02: a console of its own (CREATE_NEW_CONSOLE) for a process on the hidden desktop is
        # handed to Windows Terminal when it is the default terminal, and its window opens on the screen's desktop.
        # The launcher gives the command a console without a window (CREATE_NO_WINDOW), which its console children
        # share: no window of any class may appear here while they run.
        self.need_hidden()
        before = own_desktop_windows()
        process = subprocess.Popen(self.command(['--require'], 'chain'), stdin=subprocess.DEVNULL,
                                   stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=clean_environment(),
                                   creationflags=NO_WINDOW)
        new = {}
        try:
            started = process.stdout.readline().split()
            self.assertEqual(started[0], 'started', started)
            ours = {process.pid, int(started[1]), int(started[2])}
            self.assertEqual(process.stdout.readline().strip(), 'grandchild')
            deadline = time.time() + 2
            while time.time() < deadline:  # the grandchild runs for 3 s after its line
                new.update({h: (c, window_process(h)) for h, c in own_desktop_windows().items() if h not in before})
                time.sleep(0.05)
            self.assertEqual(process.wait(30), 0)
        finally:
            if process.poll() is None:
                process.kill()
                process.wait()
            process.stdout.close()
            process.stderr.close()
        # Console windows of any owner (Windows Terminal's is not in the command's tree); other windows of the
        # command's own processes (other programs may open windows on this desktop meanwhile).
        consoles = {h: c for h, (c, _) in new.items()
                    if c in ('CASCADIA_HOSTING_WINDOW_CLASS', 'PseudoConsoleWindow', 'ConsoleWindowClass')}
        self.assertEqual(consoles, {}, 'console windows (CASCADIA_HOSTING_WINDOW_CLASS: Windows Terminal, '
                                       'PseudoConsoleWindow, ConsoleWindowClass) opened on this desktop')
        theirs = {h: c for h, (c, pid) in new.items() if pid in ours}
        self.assertEqual(theirs, {}, 'windows of the command opened on this desktop')

    def test_everything_it_started_ends_with_the_launcher(self):
        self.need_hidden()
        process = subprocess.Popen(self.command(['--require'], 'spawn'), stdin=subprocess.DEVNULL,
                                   stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=clean_environment(),
                                   creationflags=NO_WINDOW)
        try:
            child, grandchild = (int(value) for value in process.stdout.readline().split())
        finally:
            process.kill()  # TerminateProcess: no clean-up code of the launcher runs
            process.wait()
            process.stdout.close()
            process.stderr.close()
        self.assertTrue(process_ended(child, 15), 'the command outlived the launcher')
        self.assertTrue(process_ended(grandchild, 15), 'a process the command started outlived the launcher')

    def test_it_works_inside_another_job(self):
        self.need_hidden()
        from ctypes import wintypes
        kernel32 = ctypes.WinDLL('kernel32', use_last_error=True)
        kernel32.CreateJobObjectW.restype = wintypes.HANDLE
        kernel32.AssignProcessToJobObject.argtypes = [wintypes.HANDLE, wintypes.HANDLE]
        kernel32.CloseHandle.argtypes = [wintypes.HANDLE]
        job = kernel32.CreateJobObjectW(None, None)
        self.assertTrue(job)
        helper = subprocess.Popen(
            [sys.executable, '-I', '-c', 'import subprocess, sys; sys.stdin.readline(); '
             'sys.exit(subprocess.call(sys.argv[1:], stdin=subprocess.DEVNULL))',
             *self.command(['--require'], 'exit', '9')],
            stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=clean_environment(),
                                   creationflags=NO_WINDOW)
        try:
            self.assertTrue(kernel32.AssignProcessToJobObject(job, int(helper._handle)), ctypes.get_last_error())
            out, err = helper.communicate('\n', timeout=60)
            self.assertEqual(helper.returncode, 9, err)
            self.assertEqual(out, 'to stdout\n')
        finally:
            if helper.poll() is None:
                helper.kill()
            kernel32.CloseHandle(job)

    def test_the_marker_names_the_desktop_and_a_nested_launcher_reuses_it(self):
        self.need_hidden()
        result = self.launch(['--require'], 'env')
        self.assertEqual(result.stdout.strip(), DESKTOP)
        nested = self.launch(['--require'], 'nested', str(LAUNCHER), 'nl-hidden-tests-other')
        self.assertEqual(nested.returncode, 0, nested.stderr)
        self.assertEqual(nested.stdout.strip(), DESKTOP)  # not the inner launcher's own name
        self.assertEqual(nested.stderr, '')

    def test_a_console_is_read_through_a_pipe(self):
        self.need_hidden()
        # The probe has a console without a window (CREATE_NO_WINDOW) and gives it to the launcher as its output.
        result = subprocess.run([sys.executable, '-I', '-B', self.probe, 'console', str(LAUNCHER), DESKTOP],
                                capture_output=True, text=True, env=clean_environment(), timeout=60,
                                stdin=subprocess.DEVNULL, creationflags=NO_WINDOW)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.split()[0], '0', result.stdout)
        self.assertIn('to stdout to stderr', result.stdout)

    def test_the_opt_out_runs_on_this_desktop(self):
        result = self.launch(['--require'], 'desktop', environment=clean_environment(NL_TESTS_VISIBLE_DESKTOP='1'))
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), own_desktop())
        self.assertEqual(result.stderr, '')

    def test_without_a_hidden_desktop_the_command_runs_directly_or_require_refuses(self):
        bad = 'not\\a desktop name'  # a desktop name cannot hold a backslash: CreateDesktopW refuses it
        result = self.launch([], 'desktop', desktop=bad)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(result.stdout.strip(), own_desktop())
        self.assertEqual(len(result.stderr.strip().splitlines()), 1, result.stderr)
        self.assertIn('visible desktop', result.stderr)
        refused = self.launch(['--require'], 'desktop', desktop=bad)
        self.assertEqual(refused.returncode, UNAVAILABLE)
        self.assertEqual(refused.stdout, '')
        self.assertIn('did not run', refused.stderr)

    def test_usage_and_a_missing_program(self):
        usage = subprocess.run([sys.executable, '-I', '-B', str(LAUNCHER), 'no-separator'], capture_output=True,
                               text=True, env=clean_environment(), timeout=60, stdin=subprocess.DEVNULL,
                               creationflags=NO_WINDOW)
        self.assertEqual(usage.returncode, 2)
        self.assertIn('usage', usage.stderr)
        missing = subprocess.run([sys.executable, '-I', '-B', str(LAUNCHER), '--desktop', DESKTOP, '--',
                                  str(Path(self.folder.name) / 'missing.exe')], capture_output=True, text=True,
                                 env=clean_environment(), timeout=60, stdin=subprocess.DEVNULL,
                                 creationflags=NO_WINDOW)
        self.assertEqual(missing.returncode, 127, missing.stderr)


if __name__ == '__main__':
    unittest.main()
