#pragma once

#include "nl/journal.h"

#include <array>
#include <optional>
#include <string>
#include <string_view>
#include <unordered_set>
#include <vector>

namespace nl::client {
// A checked generation's own deployed files, projected into GMod's file-library search paths.
class OwnedPaths {
 public:
  OwnedPaths(const journal::Generation& generation, const std::vector<std::string>& additional_owners);
  bool hidden(std::string_view path, std::string_view realm) const noexcept;
  bool owns_workshop_item(std::string_view item) const noexcept;

 private:
  enum class Realm : std::size_t { game, lua, data, base, count };
  using Set = std::unordered_set<std::string>;
  std::array<Set, static_cast<std::size_t>(Realm::count)> files_;
  std::array<Set, static_cast<std::size_t>(Realm::count)> dirs_;
  std::array<std::vector<std::string>, static_cast<std::size_t>(Realm::count)> prefixes_;
  Set workshop_items_;
  static std::optional<std::string> normalize(std::string_view path);
  void add_file(Realm realm, const std::string& path);
  void add_prefix(Realm realm, const std::string& path);
};
}  // namespace nl::client
