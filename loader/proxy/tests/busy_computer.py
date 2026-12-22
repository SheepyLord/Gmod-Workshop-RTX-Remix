"""For the tests of this folder that start stand-in games, on a computer that other programs keep busy.

While every processor has normal work, Windows gives a thread of lower priority one only for a moment now and then: every
few seconds, or minutes when many threads wait like that. The loader lowers three of its threads: its evidence worker and
its exit observer to below normal, its memory worker to Windows' background mode (startup.cpp, observer.cpp, telemetry.cpp).
A start waits for the first and the end of the game for the last, and the game's files stay in use until the second is done.
And a whole test run may have been lowered, as an agent's background commands were. No test here is about priorities, so
they run at normal priority, stand-ins and all.
"""
import ctypes
from ctypes import wintypes
import threading
import time

# Seconds until a stand-in that must start, answer or end counts as hung. It measures nothing.
PATIENCE = 120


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
next_thread = function(NT, 'NtGetNextThread', ctypes.c_uint32, HANDLE, HANDLE, DWORD, DWORD, DWORD, ctypes.POINTER(HANDLE))


def raise_process(pid):
    """Gives a process below normal priority that priority, and its threads below the process's own that one. No handle
    is kept: a held process that has ended stays in Windows' list, where the loader looks for running games."""
    process, thread = open_process(0x600, False, pid), None  # to query and to set; None when it has just ended
    if process and get_class(process) in (0x40, 0x4000):  # IDLE_ and BELOW_NORMAL_PRIORITY_CLASS
        set_class(process, 0x20)  # NORMAL_PRIORITY_CLASS
    while process:
        following = HANDLE()
        none_left = next_thread(process, thread, 0x60, 0, 0, ctypes.byref(following))  # to query and to set
        if thread:
            close(thread)
        if none_left:
            close(process)
            return
        thread = following.value
        if get_priority(thread) < 0:
            set_priority(thread, 0)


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
