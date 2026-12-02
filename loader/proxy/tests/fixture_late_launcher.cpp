// A future launcher that has already entered LauncherMain before a menu DLL asks for wsock32 by name.
#include <windows.h>
#include <shellapi.h>
#include <array>
#include <cstring>
#include <filesystem>
#include "host_logic.h"

extern "C" __declspec(dllexport) int LauncherMain(HINSTANCE, HINSTANCE, LPSTR, int) {
  const auto bin = std::filesystem::current_path() / L"bin" / L"win64";
  const auto entry = GetProcAddress(GetModuleHandleW((bin / L"launcher.dll").c_str()), "LauncherMain");
  const auto proxy = bin / L"wsock32.dll";
  if (!entry || GetModuleHandleW(proxy.c_str())) return 30;
  std::array<char, 14> before{};
  std::memcpy(before.data(), reinterpret_cast<const char*>(entry), before.size());
  if (!LoadLibraryW((bin / L"engine.dll").c_str()) || GetModuleHandleW(proxy.c_str())) return 31;
  // The menu searches the game's DLL folder. Make that search explicit for this synthetic root executable.
  if (!SetDllDirectoryW(bin.c_str())) return 32;
  const HMODULE late = LoadLibraryW(L"wsock32.dll");
  if (!late || late != GetModuleHandleW(proxy.c_str())) return 33;
  const bool unchanged = std::memcmp(before.data(), reinterpret_cast<const char*>(entry), before.size()) == 0;
  int argc{};
  auto argv = CommandLineToArgvW(GetCommandLineW(), &argc);
  const int result = argv ? host_main(argc, argv, unchanged ? "launcher_main=1\nlauncher_unchanged=1\n"
                                                           : "launcher_main=1\nlauncher_unchanged=0\n") : 34;
  LocalFree(argv);
  return result;
}
