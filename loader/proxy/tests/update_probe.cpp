#ifdef NL_TEST_HOOKS
#include <windows.h>
#include <filesystem>
#include <fstream>
#include <string>

// The synthetic host stands in for the menu's no-argument request, then presses the actual native dialog button.
int update_probe(const wchar_t* marker) {
  wchar_t name[16]{};
  if (!GetEnvironmentVariableW(L"NATIVE_LOADER_UPDATE_PROXY", name, 16)) return 70;
  auto module = GetModuleHandleW(name);
  const auto request =
      module ? reinterpret_cast<void(WINAPI*)()>(GetProcAddress(module, "NativeLoaderReviewUpdate")) : nullptr;
  if (!request) return 71;
  request();
  request();  // a duplicate request must leave just one window
  bool clicked = false;
  std::wstring text;
  for (int i = 0; i < 500; ++i) {
    HWND window = nullptr;
    while ((window = FindWindowExW(nullptr, window, L"#32770", L"Loader update"))) {
      DWORD pid{};
      GetWindowThreadProcessId(window, &pid);
      if (pid == GetCurrentProcessId()) break;
    }
    if (window) {
      wchar_t line[2048]{};
      GetWindowTextW(GetDlgItem(window, 100), line, 2048);
      text = line;
      const auto button = GetDlgItem(window, 101);
      if (!clicked && IsWindowEnabled(button)) {
        if (GetFileAttributesW(L"native-loader/test-update-source/decline") != INVALID_FILE_ATTRIBUTES) {
          SendMessageW(window, WM_COMMAND, IDCANCEL, 0);
          text = L"Declined.";
          break;
        }
        if (text.find(L"test-only") == text.npos || text.find(L"wsock32.dll") == text.npos) return 72;
        SendMessageW(button, BM_CLICK, 0, 0);
        clicked = true;
      }
      if (text.starts_with(L"Both files are ready.") || text.starts_with(L"No update information") ||
          text.starts_with(L"The loader update stopped.") || text.find(L"project has paused") != text.npos) {
        SendMessageW(window, WM_COMMAND, IDCANCEL, 0);
        break;
      }
    }
    Sleep(30);
  }
  const auto length =
      WideCharToMultiByte(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), nullptr, 0, nullptr, nullptr);
  std::string utf8(length, 0);
  WideCharToMultiByte(CP_UTF8, 0, text.data(), static_cast<int>(text.size()), utf8.data(), length, nullptr, nullptr);
  std::ofstream(std::filesystem::path(marker), std::ios::binary) << utf8;
  for (int i = 0; i < 1200 && GetFileAttributesW(L"native-loader/test-update-source/hold") != INVALID_FILE_ATTRIBUTES;
       ++i)
    Sleep(50);
  return text.empty() ? 73 : 0;
}
#endif
