// Installed under synthetic game names. Its exit code reports both real client checks for the working folder.
#include "former_rtx.h"
#include "leftovers.h"
#include <windows.h>
#include <process.h>
#include <string_view>

int wmain(int argc, wchar_t** argv) {
  if (argc == 1) {
    const auto root = std::filesystem::current_path();
    return (nl::client::another_game(root) ? 1 : 0) | (nl::client::another_game_running(root) ? 2 : 0);
  }
  if (argc == 2 && std::wstring_view(argv[1]) == L"--hold") {
    Sleep(15000);  // the test holds our process handle and ends us as soon as its sibling has answered
    return 0;
  }
  if (argc != 2 || std::wstring_view(argv[1]) != L"--parent") return 10;
  // A root gmod.exe starting bin\win64\gmod.exe is the x86-64 game's real parent in the snapshot.
  const auto child = reinterpret_cast<HANDLE>(_wspawnl(_P_NOWAIT, L"bin\\win64\\gmod.exe", L"gmod.exe",
                                                      static_cast<const wchar_t*>(nullptr)));
  if (child == INVALID_HANDLE_VALUE) return 11;
  DWORD code = 12;
  if (WaitForSingleObject(child, 5000) == WAIT_OBJECT_0) {
    if (!GetExitCodeProcess(child, &code)) code = 13;
  } else {
    TerminateProcess(child, 12);
    WaitForSingleObject(child, 5000);
  }
  CloseHandle(child);
  return static_cast<int>(code);
}
