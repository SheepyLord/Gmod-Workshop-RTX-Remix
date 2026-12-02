#include "nl/game.h"
#include "nl/fs.h"

#include <windows.h>

namespace nl::game {
namespace {
bool equal(std::wstring_view a, std::wstring_view b) noexcept {
  return CompareStringOrdinal(a.data(), static_cast<int>(a.size()), b.data(), static_cast<int>(b.size()), TRUE) == CSTR_EQUAL;
}
}  // namespace

std::string_view executable(Layout layout) noexcept {
  switch (layout) {
    case Layout::bin_win64: return "bin/win64/gmod.exe";
    case Layout::game_root: return "gmod_win64.exe";
    default: return {};
  }
}

Layout layout_of_image(const std::filesystem::path& root, std::wstring_view image) {
  const auto given = std::filesystem::path(image).lexically_normal().wstring();
  for (const Layout layout : kLayouts) {
    const auto expected = std::filesystem::absolute(fs::join(root, executable(layout))).lexically_normal().wstring();
    if (equal(given, expected)) return layout;
  }
  return Layout::none;
}

bool is_game_process_name(std::wstring_view name) noexcept {
  return equal(name, L"gmod.exe") || equal(name, L"gmod_win64.exe");
}

bool is_root_gmod(const std::filesystem::path& root, std::wstring_view image) {
  const auto given = std::filesystem::path(image).lexically_normal().wstring();
  return equal(given, std::filesystem::absolute(fs::join(root, "gmod.exe")).lexically_normal().wstring());
}

Layout installed_layout(const std::filesystem::path& root) {
  for (const Layout layout : kLayouts) {
    std::error_code error;
    if (std::filesystem::is_regular_file(fs::join(root, executable(layout)), error)) return layout;
  }
  return Layout::none;
}

}  // namespace nl::game
