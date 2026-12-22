// The synthetic game's own work, after the loader had its turn: see host_logic.h.
#include <windows.h>
#include <mmsystem.h>
#include <cstdio>
#include <cwchar>
#include "host_logic.h"
#include "activation_probe.h"
#include "session_probe.h"
#ifdef NL_TEST_HOOKS
int update_probe(const wchar_t* marker, bool check = false);
int auto_update_probe(const wchar_t* marker, bool withdraw);
#endif

const char* g_host_winmain_arguments = nullptr;

namespace {
// Whether a loaded module is System32's file. The loader's proxies have the system DLLs' names, so the name
// alone does not say which one the game got.
bool from_system32(HMODULE module) {
  static wchar_t path[32768];
  wchar_t system[MAX_PATH]{};
  const UINT system_length = GetSystemDirectoryW(system, MAX_PATH);
  const DWORD path_length = module ? GetModuleFileNameW(module, path, 32768) : 0;
  return system_length && path_length > system_length && path[system_length] == L'\\' &&
      CompareStringOrdinal(path, static_cast<int>(system_length), system, static_cast<int>(system_length), TRUE) == CSTR_EQUAL;
}

// With NL_TEST_LOAD_WSOCK32=1: load wsock32.dll by its bare name, as an engine DLL's import does, and call
// through it. The marker then says which file Windows took and that the call arrived.
void wsock32_lines(char* lines, std::size_t capacity) {
  lines[0] = '\0';
  wchar_t wanted[4]{};
  if (GetEnvironmentVariableW(L"NL_TEST_LOAD_WSOCK32", wanted, 4) != 1 || wanted[0] != L'1') return;
  const HMODULE module = LoadLibraryW(L"wsock32.dll");
  using Htonl = unsigned long (WINAPI*)(unsigned long);
  const auto htonl = module ? reinterpret_cast<Htonl>(GetProcAddress(module, "htonl")) : nullptr;
  std::snprintf(lines, capacity, "wsock32_loaded=%d\nwsock32_from_system32=%d\nwsock32_htonl=%lu\n",
                module != nullptr, from_system32(module), htonl ? htonl(0x01020304ul) : 0ul);
}

// With NL_TEST_AWAIT_LOG=1: a loader that refused its route writes the reason from a thread, which Windows
// starts once the loader lock is free. The test reads the log after this process ends, so give that thread
// its moment: until the log has something in it. The count only ends the wait for a log that never comes.
void await_log(const wchar_t* path) {
  wchar_t wanted[4]{};
  if (GetEnvironmentVariableW(L"NL_TEST_AWAIT_LOG", wanted, 4) != 1 || wanted[0] != L'1') return;
  for (int i = 0; i < 6000; ++i) {
    WIN32_FILE_ATTRIBUTE_DATA data{};
    if (GetFileAttributesExW(path, GetFileExInfoStandard, &data) && (data.nFileSizeLow || data.nFileSizeHigh)) return;
    Sleep(10);
  }
}
}  // namespace

int host_main(int argc, wchar_t** argv, const char* marker_lines) {
  if (argc < 3) return 2;
#ifdef NL_TEST_HOOKS
  if (std::wcscmp(argv[1],L"--review-update")==0) return update_probe(argv[2]);
  if (std::wcscmp(argv[1],L"--check-update")==0) return update_probe(argv[2], true);
  if (std::wcscmp(argv[1],L"--auto-update")==0) return auto_update_probe(argv[2], false);
  if (std::wcscmp(argv[1],L"--auto-withdraw")==0) return auto_update_probe(argv[2], true);
#endif
  FILETIME time{};
  GetSystemTimeAsFileTime(&time);
  if (std::wcscmp(argv[1], L"--m4-probe") == 0) return activation_probe(argv[2], time);
  if (std::wcscmp(argv[1], L"--m5-probe") == 0) return argc < 4 ? 2 : session_probe(argv[2], argv[3]);
  if (std::wcscmp(argv[1], L"--m4-hold") == 0) {
    const HANDLE ready = CreateFileW(argv[2], GENERIC_WRITE, FILE_SHARE_READ, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
    if (ready == INVALID_HANDLE_VALUE) return 13;
    CloseHandle(ready);
    Sleep(600000);  // the test ends this game; the time only ends one whose test is gone
    return 0;
  }
  const auto stamp = (static_cast<unsigned long long>(time.dwHighDateTime) << 32) | time.dwLowDateTime;
  char wsock32[160]{};
  wsock32_lines(wsock32, sizeof(wsock32));
  char claim[32]{};
  const DWORD claim_size = GetEnvironmentVariableA("NATIVE_LOADER_CLAIM", claim, sizeof(claim));
  if (claim_size >= sizeof(claim)) return 5;
  const bool unset = !claim_size && GetLastError() == ERROR_ENVVAR_NOT_FOUND;
  char marker[768]{};
  const int length = std::snprintf(marker, sizeof(marker),
                                    "host_main_filetime=%llu\nlog_present_at_main=%d\ntimeGetTime=%lu\nwinmm_from_system32=%d\n"
                                    "host_pid=%lu\nclaim=%s\n%s%s",
                                    stamp, GetFileAttributesW(argv[2]) != INVALID_FILE_ATTRIBUTES, timeGetTime(),
                                    from_system32(GetModuleHandleW(L"winmm.dll")), GetCurrentProcessId(), unset ? "unset" : claim,
                                    wsock32, marker_lines ? marker_lines : "");
  const HANDLE file = CreateFileW(argv[1], GENERIC_WRITE, 0, nullptr, CREATE_ALWAYS, FILE_ATTRIBUTE_NORMAL, nullptr);
  if (file == INVALID_HANDLE_VALUE || length <= 0 || static_cast<std::size_t>(length) >= sizeof(marker)) return 3;
  DWORD written{};
  const bool ok = WriteFile(file, marker, static_cast<DWORD>(length), &written, nullptr) && written == static_cast<DWORD>(length);
  CloseHandle(file);
  await_log(argv[2]);
  return ok ? 0 : 4;
}
