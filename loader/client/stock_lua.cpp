#include "stock_lua.h"
#include "stock_lua_data.h"
#include "nl/sha256.h"

#include <algorithm>

namespace nl::client::stock_lua {
std::optional<std::string_view> expected_sha256(Build build, std::string_view path) noexcept {
  if ((build != Build::poc_x64 && build != Build::field_main) || !path.starts_with("lua/"))
    return std::nullopt;
  const auto found = std::lower_bound(kEntries.begin(), kEntries.end(), path,
      [](const Entry& entry, std::string_view target) { return std::string_view(entry.path) < target; });
  if (found == kEntries.end() || std::string_view(found->path) != path) return std::nullopt;
  return build == Build::poc_x64 ? std::string_view(found->poc_sha256)
                                 : std::string_view(found->field_sha256);
}
bool matches(Build build, std::string_view path, std::string_view contents) noexcept {
  if (contents.size() > (2U << 20) ||
      (build != Build::poc_x64 && build != Build::field_main)) return false;
  // The client binary selects the native caller profile; a remote server can still send
  // official stock Lua from a different game build. Either pinned depot version is safe.
  const auto poc = expected_sha256(Build::poc_x64, path);
  const auto field = expected_sha256(Build::field_main, path);
  if (!poc || !field) return false;
  try {
    const auto actual = nl::sha256::of(contents);
    return actual == *poc || actual == *field;
  }
  catch (...) { return false; }
}
std::size_t path_count() noexcept { return kEntries.size(); }
}  // namespace nl::client::stock_lua
