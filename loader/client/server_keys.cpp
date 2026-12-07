#include "server_keys.h"

#include <algorithm>
#include <array>
#include <iterator>

namespace nl::client::server_keys {
namespace {
bool word(char ch) {
  return (ch >= 'A' && ch <= 'Z') || (ch >= 'a' && ch <= 'z') || (ch >= '0' && ch <= '9') || ch == '_';
}
bool upper(char ch) { return (ch >= 'A' && ch <= 'Z') || (ch >= '0' && ch <= '9') || ch == '_'; }
constexpr std::array<std::string_view, 7> kNotKeys{"KEY_NONE",    "KEY_FIRST",  "KEY_LAST",   "KEY_COUNT",
                                                   "MOUSE_FIRST", "MOUSE_LAST", "MOUSE_COUNT"};

void scan(std::string_view source, std::string_view prefix, std::unordered_set<std::string>& names,
          std::size_t limit) {
  std::size_t at = 0;
  while (names.size() < limit && (at = source.find(prefix, at)) != std::string_view::npos) {
    const std::size_t begin = at;
    std::size_t end = at + prefix.size();
    while (end < source.size() && upper(source[end])) ++end;
    at = end;
    // A whole token only: not the tail of a longer name (MY_KEY_P), not the head of one (KEY_Pressed), not KEY_ alone.
    if (begin > 0 && word(source[begin - 1])) continue;
    if (end < source.size() && word(source[end])) continue;
    if (end == begin + prefix.size()) continue;
    const std::string_view token = source.substr(begin, end - begin);
    if (std::find(kNotKeys.begin(), kNotKeys.end(), token) != kNotKeys.end()) continue;
    names.emplace(token);
  }
}
}  // namespace

void collect(std::string_view source, std::unordered_set<std::string>& names, std::size_t limit) {
  scan(source, "KEY_", names, limit);
  scan(source, "MOUSE_", names, limit);
}
}  // namespace nl::client::server_keys
