#ifdef NL_TEST_HOOKS
#include <windows.h>
#include <filesystem>
#include <fstream>
#include <string>

// The synthetic host stands in for the menu's no-argument request, then presses the actual native dialog button.
int update_probe(const wchar_t* marker, bool check) {
  wchar_t name[16]{};
  if (!GetEnvironmentVariableW(L"NATIVE_LOADER_UPDATE_PROXY", name, 16)) return 70;
  // By its full path in the game, as the RTX client module asks: in the main layout the executable's own WINMM.dll
  // import is System32's, loaded first under the same name as the loader's winmm.dll (ADR 0324).
  auto module = GetModuleHandleW((std::filesystem::current_path() / L"bin" / L"win64" / name).c_str());
  const auto request =
      module ? reinterpret_cast<void(WINAPI*)()>(GetProcAddress(module, check ? "NativeLoaderCheckForUpdate" : "NativeLoaderReviewUpdate")) : nullptr;
  if (!request) return 71;
  request();
  request();  // a duplicate request must leave just one window
  bool clicked = false;
  std::wstring text;
  bool done = false, seen = false;
  // Up to 90 seconds by the clock: downloads and checks are slow on a busy machine.
  for (const auto end = GetTickCount64() + 90000; !done && GetTickCount64() < end;) {
    HWND window = nullptr;
    while ((window = FindWindowExW(nullptr, window, L"#32770", L"Loader update"))) {
      DWORD pid{};
      GetWindowThreadProcessId(window, &pid);
      if (pid == GetCurrentProcessId()) break;
    }
    if (window) {
      seen = true;
      // The button before the text: the window writes the text and then enables the button (update_window.cpp), so a
      // text read after the button was found enabled is the one the button belongs to.
      const auto button = GetDlgItem(window, 101);
      const bool ready = IsWindowEnabled(button) != FALSE;
      wchar_t line[2048]{};
      GetWindowTextW(GetDlgItem(window, 100), line, 2048);
      text = line;
      if (!clicked && ready) {
        if (GetFileAttributesW(L"native-loader/test-update-source/decline") != INVALID_FILE_ATTRIBUTES) {
          SendMessageW(window, WM_COMMAND, IDCANCEL, 0);
          text = L"Declined.";
          done = true;
          continue;
        }
        if (text.find(L"test-only") == text.npos || text.find(L"wsock32.dll") == text.npos) return 72;
        // The button's own notification to the dialog: BM_CLICK goes through simulated mouse input, which a
        // person using the machine at the same moment can take away.
        SendMessageW(window, WM_COMMAND, MAKEWPARAM(101, BN_CLICKED), reinterpret_cast<LPARAM>(button));
        clicked = true;
      }
      if (text.starts_with(L"Both files are ready.") || text.starts_with(L"No update information") ||
          text.starts_with(L"The approval was withdrawn.") ||
          text.find(L"The loader update stopped.") != text.npos || text.find(L"project has paused") != text.npos) {
        SendMessageW(window, WM_COMMAND, IDCANCEL, 0);
        done = true;
        continue;
      }
    }
    Sleep(30);
  }
  if (!done)  // says what the probe saw, for the test's failure message
    text = std::wstring(L"PROBE TIMEOUT window=") + (seen ? L"1" : L"0") + L" clicked=" + (clicked ? L"1" : L"0") +
           L" text=" + text;
  const auto length =
      WideCharToMultiByte(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), nullptr, 0, nullptr, nullptr);
  std::string utf8(length, 0);
  WideCharToMultiByte(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), utf8.data(), length, nullptr, nullptr);
  // Written aside and renamed: the test reads the marker as soon as it exists, never half-written.
  const auto partial = std::filesystem::path(marker).concat(L".partial");
  std::ofstream(partial, std::ios::binary) << utf8;
  MoveFileExW(partial.c_str(), marker, MOVEFILE_REPLACE_EXISTING);
  // Until the test lets the game go; the count only ends a game whose test is gone.
  for (int i = 0; i < 6000 && GetFileAttributesW(L"native-loader/test-update-source/hold") != INVALID_FILE_ATTRIBUTES;
       ++i)
    Sleep(50);
  return text.empty() ? 73 : 0;
}
#endif
