// A stand-in for the main branches' bin\win64\launcher.dll (ADR 0308). Like Garry's Mod's, it imports
// WSOCK32.dll by name (WSAStartup, WSACleanup), which is how the loader's wsock32.dll gets into the game, and
// reaches the synthetic game's work (host_logic.cpp) from LauncherMain. The plain fixture exports the function
// below as LauncherMain. The marker records that this body ran, including through the alternate export.
#include <windows.h>
#include <winsock.h>
#include <shellapi.h>
#include <cstdio>
#include <cstring>
#include "host_logic.h"

extern "C" __declspec(dllexport) int FixtureLauncherMain(HINSTANCE, HINSTANCE, LPSTR command_line, int) {
  WSADATA data{};
  const int startup = WSAStartup(MAKEWORD(1, 1), &data);
  // The executable read its lpCmdLine before the loader's start-up could change the process command line.
  // The loader hands LauncherMain the same part of the command line as it is now: inside the text
  // GetCommandLineA() returns, and ending where that text ends.
  const char* line = GetCommandLineA();
  const std::size_t line_length = line ? std::strlen(line) : 0;
  const bool inside = line && command_line && command_line >= line && command_line <= line + line_length;
  g_host_winmain_arguments = command_line;
  char lines[160]{};
  std::snprintf(lines, sizeof(lines), "launcher_main=1\nwsa_startup=%d\nlauncher_arguments_current=%d\n", startup, inside);
  int argc = 0;
  wchar_t** argv = CommandLineToArgvW(GetCommandLineW(), &argc);
  const int result = argv ? host_main(argc, argv, lines) : 2;
  if (argv) LocalFree(argv);
  if (!startup) WSACleanup();
  return result;
}
