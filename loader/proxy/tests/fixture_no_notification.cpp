// Build the bootstrap with a failing notification registration, or with that export missing altogether.
// All forwarding lookups, including ordinals, and the code that handles either failure are the real ones.
#include <windows.h>
#include <cstring>

static FARPROC WINAPI fixture_lookup(HMODULE module, LPCSTR name);
#define GetProcAddress fixture_lookup
#include "../bootstrap.cpp"
#undef GetProcAddress

static LONG NTAPI cannot_register(ULONG, nl::proxy::NotificationCallback, void*, void**) { return -1; }

static FARPROC WINAPI fixture_lookup(HMODULE module, LPCSTR name) {
  if (!IS_INTRESOURCE(name) && std::strcmp(name, "LdrRegisterDllNotification") == 0) {
    wchar_t missing[2]{};
    if (GetEnvironmentVariableW(L"NL_TEST_NO_NOTIFICATION_API", missing, 2) == 1 && missing[0] == L'1') return nullptr;
    return reinterpret_cast<FARPROC>(&cannot_register);
  }
  return GetProcAddress(module, name);
}
