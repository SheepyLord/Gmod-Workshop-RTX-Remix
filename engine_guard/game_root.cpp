#include "game_root.h"

#include <windows.h>

#include <algorithm>

namespace nl::engine_guard {
namespace {
constexpr DWORD kPathChars = 32768;  // room for the terminating NUL of an extended Windows path
constexpr std::wstring_view kSeparators = L"\\/";

wchar_t fold(wchar_t c) noexcept {
  if (c >= L'A' && c <= L'Z') return c + (L'a' - L'A');
  return c == L'/' ? L'\\' : c;
}

bool begins_with(std::wstring_view text, std::wstring_view literal) noexcept {
  if (text.size() < literal.size()) return false;
  for (std::size_t i = 0; i < literal.size(); ++i)
    if (fold(text[i]) != literal[i]) return false;
  return true;
}
}  // namespace

std::wstring_view root_from_module_path(std::wstring_view path) noexcept {
  if (path.size() >= kPathChars || path.find(L'\0') != path.npos) return {};
  constexpr std::wstring_view suffix = L"\\garrysmod\\lua\\bin\\";
  const auto slash = path.find_last_of(kSeparators);
  if (slash == path.npos || slash + 1 < suffix.size()) return {};
  const auto name = path.substr(slash + 1);
  if (name.size() <= 4 || name.find(L':') != name.npos || !begins_with(name.substr(name.size() - 4), L".dll"))
    return {};
  const auto end = slash + 1 - suffix.size();
  if (!begins_with(path.substr(end), suffix)) return {};

  // GetModuleFileNameW can retain the extended drive or UNC prefix used to load the DLL. A drive-relative
  // path, a device namespace or a UNC server without a share cannot anchor writes to an install.
  const bool extended = begins_with(path, L"\\\\?\\");
  const bool unc = extended ? begins_with(path, L"\\\\?\\unc\\") : begins_with(path, L"\\\\");
  std::size_t at = extended ? 4 : 0;
  if (unc) {
    at = extended ? 8 : 2;  // first character of the server name
  } else {
    if (end < at + 2 || fold(path[at]) < L'a' || fold(path[at]) > L'z' || path[at + 1] != L':' ||
        fold(path[at + 2]) != L'\\') return {};
    at += 3;
    if (end + 1 == at) return path.substr(0, at);
  }

  const auto root = path.substr(0, end);
  unsigned components = 0;
  while (at < root.size()) {
    const auto next = root.find_first_of(kSeparators, at);
    const auto component = root.substr(at, next - at);
    // Ordinary Win32 paths can lose trailing spaces when opened, including the spaces after "..".
    if (component.find_first_not_of(L". ") == component.npos || component.find(L':') != component.npos)
      return {};
    ++components;
    if (next == root.npos) break;
    at = next + 1;
  }
  if ((unc && components < 2) || root.empty() || fold(root.back()) == L'\\') return {};
  return root;
}

const std::wstring& garrysmod_folder() noexcept {
  static const std::wstring folder = []() -> std::wstring {
    try {
      HMODULE self = nullptr;
      if (!GetModuleHandleExW(GET_MODULE_HANDLE_EX_FLAG_FROM_ADDRESS | GET_MODULE_HANDLE_EX_FLAG_UNCHANGED_REFCOUNT,
                              reinterpret_cast<LPCWSTR>(&garrysmod_folder), &self)) return {};
      std::wstring path(kPathChars, L'\0');
      const DWORD length = GetModuleFileNameW(self, path.data(), kPathChars);
      if (!length || length >= kPathChars) return {};
      path.resize(length);
      const auto root = root_from_module_path(path);
      if (root.empty()) return {};
      // Keep the spelling of the folder Windows loaded, including the separator already present at a drive root.
      const std::size_t start = root.size() + (fold(root.back()) == L'\\' ? 0 : 1);
      path.resize(start + std::wstring_view(L"garrysmod").size());
      std::replace(path.begin(), path.end(), L'/', L'\\');
      return path;
    } catch (...) {
      return {};
    }
  }();
  return folder;
}

}  // namespace nl::engine_guard
