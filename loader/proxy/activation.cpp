#include "activation.h"

namespace nl::proxy {
namespace {
wchar_t folded(wchar_t c) noexcept {
  if (c >= L'A' && c <= L'Z') return c + (L'a' - L'A');
  return c == L'/' ? L'\\' : c;
}
bool whitespace(wchar_t c) noexcept { return c == L' ' || c == L'\t'; }
}  // namespace

bool path_equal(std::wstring_view left, std::wstring_view right) noexcept {
  if (left.size() != right.size()) return false;
  for (std::size_t i = 0; i < left.size(); ++i) {
    if (folded(left[i]) != folded(right[i])) return false;
  }
  return true;
}

namespace {
constexpr std::wstring_view kBinWin64 = L"\\bin\\win64";

// The first `length` characters of the path `full`, if they name an absolute drive or UNC folder this code
// accepts as a game root; empty otherwise. A drive's root is returned with its separator ("C:\").
std::wstring_view accepted_root(std::wstring_view full, std::size_t length) noexcept {
  const auto root = full.substr(0, length);
  // Only absolute drive or UNC paths supplied by GetModuleFileNameW are valid.
  if (root.size() >= 2 && folded(root[0]) >= L'a' && folded(root[0]) <= L'z' &&
      root[1] == L':' && full.size() > 2 && folded(full[2]) == L'\\') {
    return root.size() == 2 ? full.substr(0, 3) : root;
  }
  if (root.size() > 2 && folded(root[0]) == L'\\' && folded(root[1]) == L'\\') {
    const auto share_separator = root.find_first_of(L"\\/", 2);
    if (share_separator != std::wstring_view::npos && share_separator + 1 < root.size()) return root;
  }
  return {};
}

std::wstring_view folder_of(std::wstring_view path) noexcept {
  const auto separator = path.find_last_of(L"\\/");
  return separator == std::wstring_view::npos ? std::wstring_view{} : path.substr(0, separator);
}
std::wstring_view name_of(std::wstring_view path) noexcept {
  const auto separator = path.find_last_of(L"\\/");
  return separator == std::wstring_view::npos ? path : path.substr(separator + 1);
}
// A folder as it compares with another: a drive's root has its separator ("C:\"), which folder_of drops ("C:").
std::wstring_view without_separator(std::wstring_view folder) noexcept {
  if (!folder.empty() && folded(folder.back()) == L'\\') folder.remove_suffix(1);
  return folder;
}
// The names Garry's Mod gives its 64-bit game where a winmm.dll beside it loads with it.
bool game_name(std::wstring_view name) noexcept { return path_equal(name, L"gmod.exe") || path_equal(name, L"gmod_win64.exe"); }
}  // namespace

bool in_folder(std::wstring_view file, std::wstring_view folder) noexcept {
  return !folder.empty() && path_equal(without_separator(folder_of(file)), without_separator(folder));
}

std::wstring_view module_root(std::wstring_view module, Proxy proxy) noexcept {
  const auto folder = folder_of(module);
  if (folder.size() <= kBinWin64.size() || !path_equal(name_of(module), file_name(proxy)) ||
      !path_equal(folder.substr(folder.size() - kBinWin64.size()), kBinWin64)) return {};
  return accepted_root(module, folder.size() - kBinWin64.size());
}

bool command_line_has_token(std::wstring_view line, std::wstring_view token, bool allow_assignment) noexcept {
  std::size_t pos = 0;
  while (pos < line.size()) {
    while (pos < line.size() && whitespace(line[pos])) ++pos;
    if (pos == line.size()) break;
    bool quoted = false;
    bool matches = true;
    bool assignment = false;
    std::size_t length = 0;
    const auto emit = [&](wchar_t c) noexcept {
      if (length < token.size()) {
        if (folded(c) != folded(token[length])) matches = false;
      } else if (allow_assignment && length == token.size() && c == L'=') {
        assignment = true;
      } else if (!assignment) {
        matches = false;
      }
      ++length;
    };
    while (pos < line.size() && (quoted || !whitespace(line[pos]))) {
      std::size_t slashes = 0;
      while (pos < line.size() && line[pos] == L'\\') { ++slashes; ++pos; }
      if (pos < line.size() && line[pos] == L'"') {
        for (std::size_t i = 0; i < slashes / 2; ++i) emit(L'\\');
        if (slashes % 2) {
          emit(L'"');
          ++pos;
        } else if (quoted && pos + 1 < line.size() && line[pos + 1] == L'"') {
          emit(L'"');
          pos += 2;
        } else {
          quoted = !quoted;
          ++pos;
        }
      } else {
        for (std::size_t i = 0; i < slashes; ++i) emit(L'\\');
        if (pos < line.size() && (quoted || !whitespace(line[pos]))) emit(line[pos++]);
      }
    }
    if (matches && (length == token.size() || assignment)) return true;
  }
  return false;
}

Activation should_activate(const Process& process, Proxy proxy) noexcept {
  const auto root = module_root(process.module, proxy);
  const auto beside = !root.empty() && path_equal(folder_of(process.exe), folder_of(process.module));
  Route route = Route::none;
  if (proxy == Proxy::winmm) {
    // The other file can only have claimed a process in a layout that loads it first; then it has the start.
    if (beside && game_name(name_of(process.exe)) && !process.claimed) route = Route::entry_point;
  } else if (!root.empty()) {
    const bool in_root = in_folder(process.exe, root);
    // An older loader takes <root>\bin\win64\gmod.exe at its entry point and says so nowhere.
    const bool older = process.older_loader_beside && beside && path_equal(name_of(process.exe), L"gmod.exe");
    if ((in_root || beside) && !process.claimed && !older) route = Route::launcher_main;
  }
  return {route != Route::none, command_line_has_token(process.command_line, L"-nonativeloader"), process.environment == L"1",
          process.disable_file_exists, command_line_has_token(process.command_line, L"--type", true), route};
}

Activation should_activate(std::wstring_view exe, std::wstring_view module,
                           std::wstring_view line, std::wstring_view environment,
                           bool disable_file_exists, Proxy proxy) noexcept {
  return should_activate(Process{exe, module, line, environment, disable_file_exists}, proxy);
}
}  // namespace nl::proxy
