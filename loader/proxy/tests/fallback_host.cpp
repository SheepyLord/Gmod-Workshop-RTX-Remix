// A host that never calls LauncherMain. TempGame starts it in the synthetic game root in either layout.
#include <windows.h>
#include <tlhelp32.h>
#include <filesystem>
#include <string_view>
#include "host_logic.h"

namespace {
// A missing log cannot signal completion. After LoadLibrary returns the refusal thread, if created, is
// already in the process snapshot or has finished. Join any still running from the proxy before checking
// a silent tool or a junction. Windows' own loader pool threads can outlive the test and are left alone.
bool wait_for_proxy_workers(HMODULE proxy) {
  using QueryThread = LONG (NTAPI*)(HANDLE, ULONG, void*, ULONG, ULONG*);
  const auto query = reinterpret_cast<QueryThread>(GetProcAddress(GetModuleHandleW(L"ntdll.dll"), "NtQueryInformationThread"));
  if (!query) return false;
  const HANDLE snapshot = CreateToolhelp32Snapshot(TH32CS_SNAPTHREAD, 0);
  if (snapshot == INVALID_HANDLE_VALUE) return false;
  THREADENTRY32 entry{sizeof(entry)};
  BOOL more = Thread32First(snapshot, &entry);
  bool ok = more != FALSE;
  while (more && ok) {
    if (entry.th32OwnerProcessID == GetCurrentProcessId() && entry.th32ThreadID != GetCurrentThreadId()) {
      const HANDLE thread = OpenThread(THREAD_QUERY_INFORMATION | SYNCHRONIZE, FALSE, entry.th32ThreadID);
      if (!thread) {
        ok = GetLastError() == ERROR_INVALID_PARAMETER;  // already gone
      } else {
        void* start{};
        MEMORY_BASIC_INFORMATION memory{};
        // ThreadQuerySetWin32StartAddress (9) gives the entry passed to CreateThread.
        const bool known = query(thread, 9, &start, sizeof(start), nullptr) >= 0 && start && VirtualQuery(start, &memory, sizeof(memory));
        if (!known || memory.AllocationBase == proxy) ok = WaitForSingleObject(thread, 5000) == WAIT_OBJECT_0;
        CloseHandle(thread);
      }
    }
    more = Thread32Next(snapshot, &entry);
  }
  const bool finished = !more && GetLastError() == ERROR_NO_MORE_FILES;
  CloseHandle(snapshot);
  return ok && finished;
}
}  // namespace

int wmain(int argc, wchar_t** argv) {
  if (argc != 4) return 40;
  const std::wstring_view mode = argv[3];
  const auto bin = std::filesystem::current_path() / L"bin" / L"win64";
  const auto proxy = bin / L"wsock32.dll";
  // The loader's code: the forwarding wsock32.dll hands it the launcher route, and it is the file that waits for
  // launcher.dll and writes a refusal (ADR 0324). It pins itself; the forwarder holds nothing that runs later.
  const auto loader = bin / L"winmm.dll";
  const auto launcher = bin / L"launcher.dll";
  if (GetModuleHandleW(launcher.c_str()) || GetModuleHandleW(proxy.c_str())) return 41;
  if (mode == L"free-launcher") {
    const HMODULE imported = LoadLibraryExW(launcher.c_str(), nullptr, LOAD_WITH_ALTERED_SEARCH_PATH);
    if (!imported || !FreeLibrary(imported) || GetModuleHandleW(launcher.c_str())) return 42;
  } else {
    const HMODULE loaded = LoadLibraryW(proxy.c_str());
    if (!loaded) return 43;
    if (mode == L"free-proxy") {
      if (!FreeLibrary(loaded) || !GetModuleHandleW(loader.c_str())) return 44;
      if (!LoadLibraryW((bin / L"notice.dll").c_str())) return 45;
    } else if (mode == L"engine") {
      if (!LoadLibraryW((bin / L"engine.dll").c_str())) return 46;
    } else if (mode != L"no-notification") {
      return 47;
    }
  }
  const HMODULE retained = GetModuleHandleW(loader.c_str());
  if (!retained || !wait_for_proxy_workers(retained)) return 48;
  return host_main(argc, argv, "proxy_mapped=1\n");
}
