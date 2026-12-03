// A stand-in for a Garry's Mod executable that starts the game through launcher.dll (ADR 0308): the main
// branches' <root>\gmod_win64.exe and, placed in bin\win64, the x86-64 branch's bin\win64\gmod.exe. As Garry's
// Mod's does (read from build 25375506, docs/RESEARCH.md), its WinMain puts <root>\bin\win64 first on PATH,
// loads launcher.dll from there with LOAD_WITH_ALTERED_SEARCH_PATH and calls that DLL's export LauncherMain
// with WinMain's own arguments. Like the real ones it imports WINMM.dll: Windows takes that from the
// executable's own folder if a winmm.dll is there, else from System32.
//
// Where it differs from the real executables, on purpose:
// - it uses the wide API, so that the tests' scratch folders may have names the ANSI code page cannot spell;
// - it loads the launcher for Chromium's helper roles (--type=...) too, where the real one returns earlier,
//   so that a test can see the bootstrap stay inert there;
// - with NL_TEST_WSOCK32_FIRST=1 it loads bin\win64\wsock32.dll before launcher.dll, as a game update might
//   that made another module import it first;
// - NL_TEST_ENABLE_AT_LAUNCHER clears the entry route's environment off switch after WinMain is reached;
// - the fixture without LauncherMain has an alternate export so it can still write the vanilla marker.
#include <windows.h>
#include <mmsystem.h>
#include <fstream>
#include <string>

int WINAPI WinMain(HINSTANCE instance, HINSTANCE previous, LPSTR command_line, int show) {
  // Keep the static WINMM.dll import: the linker drops an import nobody calls.
  volatile DWORD started = timeGetTime();
  (void)started;
#ifdef NL_TEST_HOOKS
  // Give the synthetic main-route process readable, unrelated WER flags before LauncherMain.
  wchar_t seed[2]{};
  if (GetEnvironmentVariableW(L"NL_TEST_SEED_WER", seed, 2) == 1 && seed[0] == L'1') {
    using SetFlags = HRESULT (WINAPI*)(DWORD);
    const auto set = reinterpret_cast<SetFlags>(GetProcAddress(GetModuleHandleW(L"kernel32.dll"), "WerSetFlags"));
    if (!set || FAILED(set(0x10))) return 27;
  }
#endif
  wchar_t enable[2]{};
  if (GetEnvironmentVariableW(L"NL_TEST_ENABLE_AT_LAUNCHER", enable, 2) == 1 && enable[0] == L'1') {
    wchar_t off[2]{};
    if (GetEnvironmentVariableW(L"NATIVE_LOADER_DISABLE", off, 2) != 1 || off[0] != L'1' ||
        !SetEnvironmentVariableW(L"NATIVE_LOADER_DISABLE", nullptr)) return 25;
  }
  std::wstring folder(32768, L'\0');
  const DWORD length = GetModuleFileNameW(instance, folder.data(), static_cast<DWORD>(folder.size()));
  if (!length || length >= folder.size()) return 20;
  folder.resize(length);
  const auto separator = folder.find_last_of(L"\\/");
  if (separator == std::wstring::npos) return 20;
  folder.resize(separator);
  // In the game root the launcher is in bin\win64; an executable that is in bin\win64 itself has it beside it.
  std::wstring bin = folder + L"\\bin\\win64";
  if (GetFileAttributesW((bin + L"\\launcher.dll").c_str()) == INVALID_FILE_ATTRIBUTES) bin = folder;
  std::wstring path(32768, L'\0');
  const DWORD path_length = GetEnvironmentVariableW(L"PATH", path.data(), static_cast<DWORD>(path.size()));
  path.resize(path_length < path.size() ? path_length : 0);
  SetEnvironmentVariableW(L"PATH", (bin + L"\\;" + path).c_str());
  wchar_t first[4]{};
  if (GetEnvironmentVariableW(L"NL_TEST_WSOCK32_FIRST", first, 4) == 1 && first[0] == L'1') {
    if (!LoadLibraryExW((bin + L"\\wsock32.dll").c_str(), nullptr, LOAD_WITH_ALTERED_SEARCH_PATH)) return 23;
  }
  const HMODULE launcher = LoadLibraryExW((bin + L"\\launcher.dll").c_str(), nullptr, LOAD_WITH_ALTERED_SEARCH_PATH);
  if (!launcher) return 21;
  using LauncherMain = int (*)(HINSTANCE, HINSTANCE, LPSTR, int);
  const auto entry = GetProcAddress(launcher, "LauncherMain");
  const auto main = reinterpret_cast<LauncherMain>(entry ? entry : GetProcAddress(launcher, "FixtureVanillaMain"));
  if (!main) return 22;
  wchar_t width[2]{};
  const DWORD length_read = GetEnvironmentVariableW(L"NL_TEST_LAUNCHER_JUMP_BYTES", width, 2);
  if (!length_read) return main(instance, previous, command_line, show);
  const auto body = GetProcAddress(launcher, "FixtureLauncherMain");
  if (!entry || !body || length_read != 1 || (width[0] != L'5' && width[0] != L'6')) return 24;
  // The hook restores itself on the first call. Record the public jump and the body's 14 bytes on both sides.
  const auto snapshot = [&](const char* name) {
    std::ofstream file(name, std::ios::binary);
    file.write(reinterpret_cast<const char*>(entry), width[0] - L'0');
    file.write(reinterpret_cast<const char*>(body), 14);
    file.close();
    return file.good();
  };
  if (!snapshot("launcher-before.bin")) return 24;
  const int result = main(instance, previous, command_line, show);
  return snapshot("launcher-after.bin") ? result : 24;
}
