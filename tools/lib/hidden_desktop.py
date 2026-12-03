"""Runs a command on a Windows desktop that is never shown, so that no window or console it or its children open
can appear on the screen or take the keyboard focus. The gate (tools/test.ps1, tools/build.ps1) and every CTest
run through it; see hidden_desktop.py.md.

usage: python tools/lib/hidden_desktop.py [--desktop NAME] [--require] -- <program> [arguments...]

The command's exit code is the launcher's, crash codes included. Its standard streams are the launcher's: a pipe
or a file is passed through as it is; a console is read through a pipe (output) or replaced by the null device
(input). Every process the command starts ends with the launcher (a kill-on-close job object).

NL_TESTS_VISIBLE_DESKTOP=1 runs the command directly, for a person who wants to look at a window. When the hidden
desktop cannot be used, the command runs directly with one line on stderr; --require makes that an error (exit 125).
"""
import ctypes
import os
import subprocess
import sys
import threading

DEFAULT_DESKTOP = 'nl-hidden-tests'
MARKER = 'NL_HIDDEN_DESKTOP'           # set for the command: the name of the desktop it runs on
OPT_OUT = 'NL_TESTS_VISIBLE_DESKTOP'   # '1': run directly on the visible desktop
EXIT_USAGE = 2
EXIT_UNAVAILABLE = 125                 # --require and the hidden desktop could not be used
EXIT_CANNOT_EXECUTE = 126
EXIT_NOT_FOUND = 127
STATUS_CONTROL_C_EXIT = 0xC000013A


def say(text):
    try:
        sys.stderr.write('hidden_desktop: %s\n' % text)
        sys.stderr.flush()
    except (OSError, ValueError, AttributeError):
        pass


def run_direct(command):
    """The command on this process's own desktop and console, exit code passed through."""
    try:
        sys.stdout.flush()
        sys.stderr.flush()
    except (OSError, ValueError, AttributeError):
        pass
    try:
        return subprocess.call(command) & 0xFFFFFFFF
    except FileNotFoundError as error:
        say('cannot start %s: %s' % (command[0], error))
        return EXIT_NOT_FOUND
    except OSError as error:
        say('cannot start %s: %s' % (command[0], error))
        return EXIT_CANNOT_EXECUTE
    except KeyboardInterrupt:
        return STATUS_CONTROL_C_EXIT


class Unavailable(Exception):
    """The hidden desktop cannot be used: the command has not run."""


if os.name == 'nt':
    from ctypes import wintypes

    kernel32 = ctypes.WinDLL('kernel32', use_last_error=True)
    user32 = ctypes.WinDLL('user32', use_last_error=True)

    class STARTUPINFOW(ctypes.Structure):
        _fields_ = [('cb', wintypes.DWORD), ('lpReserved', wintypes.LPWSTR), ('lpDesktop', wintypes.LPWSTR),
                    ('lpTitle', wintypes.LPWSTR), ('dwX', wintypes.DWORD), ('dwY', wintypes.DWORD),
                    ('dwXSize', wintypes.DWORD), ('dwYSize', wintypes.DWORD), ('dwXCountChars', wintypes.DWORD),
                    ('dwYCountChars', wintypes.DWORD), ('dwFillAttribute', wintypes.DWORD),
                    ('dwFlags', wintypes.DWORD), ('wShowWindow', wintypes.WORD), ('cbReserved2', wintypes.WORD),
                    ('lpReserved2', ctypes.c_void_p), ('hStdInput', wintypes.HANDLE),
                    ('hStdOutput', wintypes.HANDLE), ('hStdError', wintypes.HANDLE)]

    class PROCESS_INFORMATION(ctypes.Structure):
        _fields_ = [('hProcess', wintypes.HANDLE), ('hThread', wintypes.HANDLE), ('dwProcessId', wintypes.DWORD),
                    ('dwThreadId', wintypes.DWORD)]

    class SECURITY_ATTRIBUTES(ctypes.Structure):
        _fields_ = [('nLength', wintypes.DWORD), ('lpSecurityDescriptor', ctypes.c_void_p),
                    ('bInheritHandle', wintypes.BOOL)]

    class JOBOBJECT_BASIC_LIMIT_INFORMATION(ctypes.Structure):
        _fields_ = [('PerProcessUserTimeLimit', ctypes.c_int64), ('PerJobUserTimeLimit', ctypes.c_int64),
                    ('LimitFlags', wintypes.DWORD), ('MinimumWorkingSetSize', ctypes.c_size_t),
                    ('MaximumWorkingSetSize', ctypes.c_size_t), ('ActiveProcessLimit', wintypes.DWORD),
                    ('Affinity', ctypes.c_size_t), ('PriorityClass', wintypes.DWORD),
                    ('SchedulingClass', wintypes.DWORD)]

    class IO_COUNTERS(ctypes.Structure):
        _fields_ = [(name, ctypes.c_uint64) for name in (
            'ReadOperationCount', 'WriteOperationCount', 'OtherOperationCount',
            'ReadTransferCount', 'WriteTransferCount', 'OtherTransferCount')]

    class JOBOBJECT_EXTENDED_LIMIT_INFORMATION(ctypes.Structure):
        _fields_ = [('BasicLimitInformation', JOBOBJECT_BASIC_LIMIT_INFORMATION), ('IoInfo', IO_COUNTERS),
                    ('ProcessMemoryLimit', ctypes.c_size_t), ('JobMemoryLimit', ctypes.c_size_t),
                    ('PeakProcessMemoryUsed', ctypes.c_size_t), ('PeakJobMemoryUsed', ctypes.c_size_t)]

    HANDLE, DWORD, BOOL = wintypes.HANDLE, wintypes.DWORD, wintypes.BOOL
    for function, restype, argtypes in (
            (user32.CreateDesktopW, HANDLE, [wintypes.LPCWSTR, wintypes.LPCWSTR, ctypes.c_void_p, DWORD, DWORD,
                                             ctypes.c_void_p]),
            (user32.CloseDesktop, BOOL, [HANDLE]),
            (user32.GetProcessWindowStation, HANDLE, []),
            (user32.GetThreadDesktop, HANDLE, [DWORD]),
            (user32.GetUserObjectInformationW, BOOL, [HANDLE, ctypes.c_int, ctypes.c_void_p, DWORD,
                                                      ctypes.POINTER(DWORD)]),
            (kernel32.GetCurrentThreadId, DWORD, []),
            (kernel32.GetCurrentProcess, HANDLE, []),
            (kernel32.GetStdHandle, HANDLE, [DWORD]),
            (kernel32.GetConsoleMode, BOOL, [HANDLE, ctypes.POINTER(DWORD)]),
            (kernel32.DuplicateHandle, BOOL, [HANDLE, HANDLE, HANDLE, ctypes.POINTER(HANDLE), DWORD, BOOL, DWORD]),
            (kernel32.CreateFileW, HANDLE, [wintypes.LPCWSTR, DWORD, DWORD, ctypes.c_void_p, DWORD, DWORD, HANDLE]),
            (kernel32.CreatePipe, BOOL, [ctypes.POINTER(HANDLE), ctypes.POINTER(HANDLE), ctypes.c_void_p, DWORD]),
            (kernel32.ReadFile, BOOL, [HANDLE, ctypes.c_void_p, DWORD, ctypes.POINTER(DWORD), ctypes.c_void_p]),
            (kernel32.WriteFile, BOOL, [HANDLE, ctypes.c_void_p, DWORD, ctypes.POINTER(DWORD), ctypes.c_void_p]),
            (kernel32.SetEnvironmentVariableW, BOOL, [wintypes.LPCWSTR, wintypes.LPCWSTR]),
            (kernel32.CreateProcessW, BOOL, [wintypes.LPCWSTR, wintypes.LPWSTR, ctypes.c_void_p, ctypes.c_void_p,
                                             BOOL, DWORD, ctypes.c_void_p, wintypes.LPCWSTR,
                                             ctypes.POINTER(STARTUPINFOW), ctypes.POINTER(PROCESS_INFORMATION)]),
            (kernel32.CreateJobObjectW, HANDLE, [ctypes.c_void_p, wintypes.LPCWSTR]),
            (kernel32.SetInformationJobObject, BOOL, [HANDLE, ctypes.c_int, ctypes.c_void_p, DWORD]),
            (kernel32.AssignProcessToJobObject, BOOL, [HANDLE, HANDLE]),
            (kernel32.TerminateProcess, BOOL, [HANDLE, wintypes.UINT]),
            (kernel32.ResumeThread, DWORD, [HANDLE]),
            (kernel32.WaitForSingleObject, DWORD, [HANDLE, DWORD]),
            (kernel32.GetExitCodeProcess, BOOL, [HANDLE, ctypes.POINTER(DWORD)]),
            (kernel32.CloseHandle, BOOL, [HANDLE]),
            (kernel32.ExitProcess, None, [wintypes.UINT])):
        function.restype = restype
        function.argtypes = argtypes

    GENERIC_READ, GENERIC_WRITE, GENERIC_ALL = 0x80000000, 0x40000000, 0x10000000
    FILE_SHARE_READ_WRITE = 0x3
    OPEN_EXISTING = 3
    INVALID_HANDLE_VALUE = HANDLE(-1).value
    STD_HANDLES = (-10, -11, -12)  # input, output, error
    DUPLICATE_SAME_ACCESS = 0x2
    UOI_NAME = 2
    STARTF_USESTDHANDLES = 0x00000100
    CREATE_SUSPENDED = 0x00000004
    CREATE_NO_WINDOW = 0x08000000
    JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE = 0x00002000
    JobObjectExtendedLimitInformation = 9
    WAIT_TIMEOUT = 0x102
    ERROR_FILE_NOT_FOUND, ERROR_PATH_NOT_FOUND, ERROR_ACCESS_DENIED = 2, 3, 5
    ERROR_BAD_EXE_FORMAT, ERROR_DIRECTORY = 193, 267

    def object_name(handle):
        needed = DWORD()
        buffer = ctypes.create_unicode_buffer(256)
        if not user32.GetUserObjectInformationW(handle, UOI_NAME, buffer, ctypes.sizeof(buffer),
                                                ctypes.byref(needed)):
            return None
        return buffer.value

    def current_desktop():
        """The name of the desktop this thread is on, or None."""
        handle = user32.GetThreadDesktop(kernel32.GetCurrentThreadId())
        return object_name(handle) if handle else None

    def win_error(what):
        code = ctypes.get_last_error()
        return '%s failed: %s' % (what, ctypes.FormatError(code).strip() or 'error %d' % code)

    def inheritable_security():
        security = SECURITY_ATTRIBUTES()
        security.nLength = ctypes.sizeof(security)
        security.bInheritHandle = True
        return security

    def is_console(handle):
        mode = DWORD()
        return bool(kernel32.GetConsoleMode(handle, ctypes.byref(mode)))

    def copy_stream(source, target):
        """Copies the child's pipe into this process's handle until every writer is gone."""
        buffer = ctypes.create_string_buffer(1 << 16)
        read = DWORD()
        written = DWORD()
        try:
            while kernel32.ReadFile(source, buffer, len(buffer), ctypes.byref(read), None) and read.value:
                offset = 0
                while offset < read.value:
                    if not kernel32.WriteFile(target, ctypes.byref(buffer, offset), read.value - offset,
                                              ctypes.byref(written), None) or not written.value:
                        return  # the reader went away: stop copying, the pipe still drains below
                    offset += written.value
        finally:
            kernel32.CloseHandle(source)

    class Launch:
        """One run on the hidden desktop: the handles it owns are closed by close()."""

        def __init__(self):
            self.owned = []          # handles closed after the child started
            self.copiers = []        # (read end, target) pairs copied once the child runs
            self.threads = []
            self.job = None
            self.desktop = None
            self.process = None

        def null_device(self):
            handle = kernel32.CreateFileW('NUL', GENERIC_READ | GENERIC_WRITE, FILE_SHARE_READ_WRITE,
                                          ctypes.byref(inheritable_security()), OPEN_EXISTING, 0, None)
            if handle in (None, INVALID_HANDLE_VALUE):
                raise Unavailable(win_error('opening the null device'))
            self.owned.append(handle)
            return handle

        def pass_through(self, handle):
            duplicate = HANDLE()
            current = kernel32.GetCurrentProcess()
            if not kernel32.DuplicateHandle(current, handle, current, ctypes.byref(duplicate), 0, True,
                                            DUPLICATE_SAME_ACCESS):
                return None
            self.owned.append(duplicate.value)
            return duplicate.value

        def console_pipe(self, target):
            read, write = HANDLE(), HANDLE()
            if not kernel32.CreatePipe(ctypes.byref(read), ctypes.byref(write),
                                       ctypes.byref(inheritable_security()), 0):
                raise Unavailable(win_error('CreatePipe'))
            # Only the write end goes to the child: the read end must not be inherited, or EOF never comes.
            self.owned.append(write.value)
            read_end = HANDLE()
            current = kernel32.GetCurrentProcess()
            if not kernel32.DuplicateHandle(current, read, current, ctypes.byref(read_end), 0, False,
                                            DUPLICATE_SAME_ACCESS):
                kernel32.CloseHandle(read)
                raise Unavailable(win_error('DuplicateHandle'))
            kernel32.CloseHandle(read)
            self.copiers.append((read_end.value, target))
            return write.value

        def std_handles(self):
            ours = [kernel32.GetStdHandle(number) for number in STD_HANDLES]
            usable = [h if h not in (None, 0, INVALID_HANDLE_VALUE) else None for h in ours]
            console = [h is not None and is_console(h) for h in usable]
            result = []
            # Input: a console stays the launcher's (the child has none it could read); anything else passes.
            result.append(self.pass_through(usable[0]) if usable[0] and not console[0] else None)
            # Output and error: a console is fed through one pipe, so the two keep their order on the screen.
            shared = None
            for index in (1, 2):
                handle = usable[index]
                if handle is None:
                    result.append(None)
                elif console[index]:
                    if shared is None:
                        shared = self.console_pipe(handle)
                    result.append(shared)
                else:
                    result.append(self.pass_through(handle))
            null = None
            for index, handle in enumerate(result):
                if handle is None:
                    null = null or self.null_device()
                    result[index] = null
            return result

        def start(self, command, desktop_name):
            station = user32.GetProcessWindowStation()
            station_name = object_name(station) if station else None
            if not station_name:
                raise Unavailable(win_error('reading the window station name'))
            desktop = user32.CreateDesktopW(desktop_name, None, None, 0, GENERIC_ALL, None)  # opens an existing one
            if not desktop:
                raise Unavailable(win_error('CreateDesktopW(%s\\%s)' % (station_name, desktop_name)))
            self.desktop = desktop
            job = kernel32.CreateJobObjectW(None, None)
            if not job:
                raise Unavailable(win_error('CreateJobObjectW'))
            self.job = job
            limits = JOBOBJECT_EXTENDED_LIMIT_INFORMATION()
            limits.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
            if not kernel32.SetInformationJobObject(job, JobObjectExtendedLimitInformation, ctypes.byref(limits),
                                                    ctypes.sizeof(limits)):
                raise Unavailable(win_error('SetInformationJobObject'))
            handles = self.std_handles()
            startup = STARTUPINFOW()
            startup.cb = ctypes.sizeof(startup)
            startup.lpDesktop = '%s\\%s' % (station_name, desktop_name)
            startup.dwFlags = STARTF_USESTDHANDLES
            startup.hStdInput, startup.hStdOutput, startup.hStdError = handles
            line = ctypes.create_unicode_buffer(subprocess.list2cmdline(command))
            process = PROCESS_INFORMATION()
            kernel32.SetEnvironmentVariableW(MARKER, desktop_name)
            try:
                sys.stdout.flush()
                sys.stderr.flush()
            except (OSError, ValueError, AttributeError):
                pass
            # CREATE_NO_WINDOW: a console without a window for the command, which its console children share;
            # the desktop is inherited by everything it starts.
            if not kernel32.CreateProcessW(None, line, None, None, True, CREATE_SUSPENDED | CREATE_NO_WINDOW,
                                           None, None, ctypes.byref(startup), ctypes.byref(process)):
                error = ctypes.get_last_error()
                kernel32.SetEnvironmentVariableW(MARKER, None)
                if error in (ERROR_FILE_NOT_FOUND, ERROR_PATH_NOT_FOUND, ERROR_DIRECTORY):
                    raise FileNotFoundError(error, ctypes.FormatError(error).strip(), command[0])
                if error == ERROR_BAD_EXE_FORMAT:
                    raise PermissionError(error, ctypes.FormatError(error).strip(), command[0])
                ctypes.set_last_error(error)
                raise Unavailable(win_error('CreateProcessW on %s' % startup.lpDesktop))
            kernel32.SetEnvironmentVariableW(MARKER, None)
            self.process = process.hProcess
            if not kernel32.AssignProcessToJobObject(job, process.hProcess):
                reason = win_error('AssignProcessToJobObject')
                kernel32.TerminateProcess(process.hProcess, 1)  # it never ran: it was created suspended
                kernel32.WaitForSingleObject(process.hProcess, 5000)
                kernel32.CloseHandle(process.hThread)
                raise Unavailable(reason)
            for source, target in self.copiers:
                thread = threading.Thread(target=copy_stream, args=(source, target), daemon=True)
                thread.start()
                self.threads.append(thread)
            self.copiers = []
            kernel32.ResumeThread(process.hThread)
            kernel32.CloseHandle(process.hThread)
            for handle in self.owned:  # the child has its copies
                kernel32.CloseHandle(handle)
            self.owned = []

        def wait(self):
            # Short waits, so Ctrl+C (KeyboardInterrupt) is seen between them.
            while kernel32.WaitForSingleObject(self.process, 100) == WAIT_TIMEOUT:
                pass
            code = DWORD()
            kernel32.GetExitCodeProcess(self.process, ctypes.byref(code))
            return code.value

        def close(self):
            if self.job:
                kernel32.CloseHandle(self.job)  # kill-on-close: ends whatever the command left running
                self.job = None
            for handle in self.owned:
                kernel32.CloseHandle(handle)
            self.owned = []
            for source, _ in self.copiers:
                kernel32.CloseHandle(source)
            self.copiers = []
            for thread in self.threads:  # the job's processes are gone: their pipe ends close
                thread.join(30)
            self.threads = []
            if self.process:
                kernel32.CloseHandle(self.process)
                self.process = None
            if self.desktop:
                user32.CloseDesktop(self.desktop)
                self.desktop = None

    def run_hidden(command, desktop_name):
        launch = Launch()
        try:
            launch.start(command, desktop_name)
            return launch.wait()
        except KeyboardInterrupt:
            return STATUS_CONTROL_C_EXIT
        finally:
            launch.close()


def parse(argv):
    desktop, require = DEFAULT_DESKTOP, False
    index = 0
    while index < len(argv) and argv[index] != '--':
        if argv[index] == '--desktop' and index + 1 < len(argv):
            desktop = argv[index + 1]
            index += 2
        elif argv[index] == '--require':
            require = True
            index += 1
        else:
            return None
    if index >= len(argv) - 1:
        return None
    return desktop, require, argv[index + 1:]


def main(argv):
    parsed = parse(argv)
    if parsed is None:
        say('usage: python tools/lib/hidden_desktop.py [--desktop NAME] [--require] -- <program> [arguments...]')
        return EXIT_USAGE
    desktop, require, command = parsed
    if os.environ.get(OPT_OUT) == '1':
        return run_direct(command)
    if os.name != 'nt':
        reason = 'no hidden desktop on this system'
    else:
        try:
            inside = os.environ.get(MARKER)
            if inside and current_desktop() == inside:
                return run_direct(command)  # a launcher inside a launcher: already hidden
            return run_hidden(command, desktop)
        except FileNotFoundError as error:
            say('cannot start %s: %s' % (command[0], error.strerror))
            return EXIT_NOT_FOUND
        except PermissionError as error:
            say('cannot start %s: %s' % (command[0], error.strerror))
            return EXIT_CANNOT_EXECUTE
        except Unavailable as error:
            reason = str(error)
    if require:
        say('the hidden desktop is not available (%s); --require: the command did not run' % reason)
        return EXIT_UNAVAILABLE
    say('running on the visible desktop: %s' % reason)
    return run_direct(command)


def finish(code):
    """Exits with the code as Windows reports it (0xC0000005 stays 0xC0000005), after flushing."""
    try:
        sys.stdout.flush()
        sys.stderr.flush()
    except (OSError, ValueError, AttributeError):
        pass
    if os.name == 'nt':
        kernel32.ExitProcess(code & 0xFFFFFFFF)
    sys.exit(code & 0xFF)


if __name__ == '__main__':
    finish(main(sys.argv[1:]))
