#include "nl/wine.h"

#include <windows.h>

namespace nl::wine {

namespace {

// One of Wine's ntdll exports that return a static string, or empty where ntdll has no such export.
std::string ntdll_text(const char* name) {
  using Text = const char*(__cdecl*)();
  const HMODULE ntdll = GetModuleHandleW(L"ntdll.dll");
  const auto function = ntdll ? reinterpret_cast<Text>(GetProcAddress(ntdll, name)) : nullptr;
  const char* text = function ? function() : nullptr;
  return text ? std::string(text) : std::string{};
}

}  // namespace

std::string version() {
  static const std::string value = ntdll_text("wine_get_version");
  return value;
}

std::string build_id() {
  static const std::string value = active() ? ntdll_text("wine_get_build_id") : std::string{};
  return value;
}

bool active() { return !version().empty(); }

}  // namespace nl::wine
