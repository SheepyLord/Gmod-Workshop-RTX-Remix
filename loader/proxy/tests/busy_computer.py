"""For the tests of this folder that start stand-in games, on a computer that other programs keep busy.

While every processor has normal work, Windows gives a thread of lower priority one only for a moment now and then: every
few seconds, or minutes when many threads wait like that. A whole test run may have been lowered, as an agent's background
commands were. So these tests run at normal priority, stand-ins and all. The priorities of the loader's own threads are left
alone: a start, the end of a game and its observer must not wait for a low one (observer_integration.py checks it).
"""
import ctypes
from ctypes import wintypes
import threading
import time

# Seconds until a stand-in that must start, answer or end counts as hung. It measures nothing.
PATIENCE = 120
STATUS_NO_MORE_ENTRIES = 0x8000001A
THREAD_PRIORITY_ERROR_RETURN = 0x7FFFFFFF


def function(dll, name, result, *arguments):
    found = getattr(dll, name)
    found.restype, found.argtypes = result, arguments
    return found


KERNEL, NT = ctypes.WinDLL('kernel32', use_last_error=True), ctypes.WinDLL('ntdll')
HANDLE, DWORD, BOOL = wintypes.HANDLE, wintypes.DWORD, wintypes.BOOL
create_job = function(KERNEL, 'CreateJobObjectW', HANDLE, ctypes.c_void_p, wintypes.LPCWSTR)
join_job = function(KERNEL, 'AssignProcessToJobObject', BOOL, HANDLE, HANDLE)
query_job = function(KERNEL, 'QueryInformationJobObject', BOOL, HANDLE, ctypes.c_int, ctypes.c_void_p, DWORD, ctypes.c_void_p)
this_process = function(KERNEL, 'GetCurrentProcess', HANDLE)
this_thread = function(KERNEL, 'GetCurrentThread', HANDLE)
open_process = function(KERNEL, 'OpenProcess', HANDLE, DWORD, BOOL, DWORD)
close = function(KERNEL, 'CloseHandle', BOOL, HANDLE)
get_class = function(KERNEL, 'GetPriorityClass', DWORD, HANDLE)
set_class = function(KERNEL, 'SetPriorityClass', BOOL, HANDLE, DWORD)
get_priority = function(KERNEL, 'GetThreadPriority', ctypes.c_int, HANDLE)
set_priority = function(KERNEL, 'SetThreadPriority', BOOL, HANDLE, ctypes.c_int)
thread_id = function(KERNEL, 'GetThreadId', DWORD, HANDLE)
next_thread = function(NT, 'NtGetNextThread', ctypes.c_uint32, HANDLE, HANDLE, DWORD, DWORD, DWORD, ctypes.POINTER(HANDLE))


def raise_process(pid):
    """Gives a process below normal priority that priority. No handle is kept: a held process that has ended stays in
    Windows' list, where the loader looks for running games."""
    process = open_process(0x600, False, pid)  # to query and to set; None when it has just ended
    if process:
        if get_class(process) in (0x40, 0x4000):  # IDLE_ and BELOW_NORMAL_PRIORITY_CLASS
            set_class(process, 0x20)  # NORMAL_PRIORITY_CLASS
        close(process)


def low_threads(pid):
    """The threads of a process below its own priority: {thread id: how far}, -4 in Windows' background mode."""
    process, thread, found = open_process(0x400, False, pid), None, {}
    if not process:
        raise ctypes.WinError(ctypes.get_last_error())
    try:
        while True:
            following = HANDLE()
            status = next_thread(process, thread, 0x40, 0, 0, ctypes.byref(following))  # THREAD_QUERY_INFORMATION
            if status == STATUS_NO_MORE_ENTRIES:
                if not thread:
                    raise AssertionError(f'no threads observed for live process {pid}')
                return found
            if status or not following:
                raise AssertionError(f'NtGetNextThread for PID {pid} failed with NTSTATUS 0x{status:08X}')
            if thread:
                close(thread)
            thread = following.value
            priority = get_priority(thread)
            if priority == THREAD_PRIORITY_ERROR_RETURN:
                raise ctypes.WinError(ctypes.get_last_error())
            if priority < 0:
                tid = thread_id(thread)
                if not tid:
                    raise ctypes.WinError(ctypes.get_last_error())
                found[tid] = priority
    finally:
        if thread:
            close(thread)
        close(process)


def keep_normal_priority():
    """Does that from now on, twenty times a second, for this process, every one it starts, and theirs."""
    job = create_job(None, None)  # its processes' children join it by themselves
    if not job or not join_job(job, this_process()):
        raise ctypes.WinError(ctypes.get_last_error())

    def work():
        set_priority(this_thread(), 2)  # THREAD_PRIORITY_HIGHEST: it must not wait for a processor itself
        listed = (ctypes.c_size_t * 1024)()  # JOBOBJECT_BASIC_PROCESS_ID_LIST: two counts of 32 bits, then the ids
        while True:
            if query_job(job, 3, listed, ctypes.sizeof(listed), None):
                for pid in listed[1:1 + (listed[0] >> 32)]:
                    raise_process(pid)
            time.sleep(.05)
    set_class(this_process(), 0x20)
    threading.Thread(target=work, daemon=True).start()
