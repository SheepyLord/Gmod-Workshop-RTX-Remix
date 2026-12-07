#include "owned_paths.h"

#include <algorithm>
#include <cctype>

namespace nl::client {
namespace {
constexpr std::string_view kOwner = "gmod-rtx-remix";
bool begins(std::string_view value, std::string_view prefix) {
  return value.starts_with(prefix);
}
std::size_t index_of(std::string_view realm) {
  std::string upper;
  upper.reserve(realm.size());
  for (const unsigned char c : realm) upper += static_cast<char>(std::toupper(c));
  if (upper == "GAME" || upper == "MOD") return 0;
  if (upper == "LUA" || upper == "LCL" || upper == "LSV") return 1;
  if (upper == "DATA") return 2;
  if (upper == "BASE_PATH") return 3;
  return 4;
}
}  // namespace

std::optional<std::string> OwnedPaths::normalize(std::string_view path) {
  if (path.empty() || path.front() == '/' || path.front() == '\\' || path.find(':') != path.npos ||
      path.find('\0') != path.npos) return std::nullopt;
  std::string result;
  std::string segment;
  auto append = [&]() -> bool {
    if (segment == "..") return false;
    if (!segment.empty() && segment != ".") {
      if (!result.empty()) result += '/';
      result += segment;
    }
    segment.clear();
    return true;
  };
  for (const unsigned char c : path) {
    if (c == '/' || c == '\\') {
      if (!append()) return std::nullopt;
    } else segment += c >= 'A' && c <= 'Z' ? static_cast<char>(c + ('a' - 'A')) : static_cast<char>(c);
  }
  if (!append() || result.empty()) return std::nullopt;
  return result;
}
void OwnedPaths::add_file(Realm realm, const std::string& path) {
  const auto index = static_cast<std::size_t>(realm);
  files_[index].insert(path);
  if (realm == Realm::game && begins(path, "addons/")) {
    const auto end = path.find('/', 7);
    if (end != std::string::npos) dirs_[index].insert(path.substr(0, end));
  }
  if (realm == Realm::data && begins(path, "native-loader/")) dirs_[index].insert("native-loader");
  if (realm == Realm::base && begins(path, "native-loader/")) dirs_[index].insert("native-loader");
  if (realm == Realm::base && begins(path, "rtx-remix/")) dirs_[index].insert("rtx-remix");
}
void OwnedPaths::add_prefix(Realm realm, const std::string& path) {
  prefixes_[static_cast<std::size_t>(realm)].push_back(path);
}
OwnedPaths::OwnedPaths(const journal::Generation& generation, const std::vector<std::string>& additional_owners) {
  Set owners{std::string(kOwner)};
  owners.insert(additional_owners.begin(), additional_owners.end());
  workshop_items_.insert("3829070317");  // The distribution item can stay subscribed beside a local test package.
  for (const auto& file : generation.files) {
    if (!owners.contains(file.package)) continue;
    const auto path = normalize(file.path);
    if (!path) continue;
    add_file(Realm::base, *path);
    if (begins(*path, "garrysmod/")) add_file(Realm::game, path->substr(10));
    if (begins(*path, "garrysmod/lua/")) add_file(Realm::lua, path->substr(14));
    if (begins(*path, "garrysmod/addons/")) {
      const auto lua_folder = path->find("/lua/", sizeof("garrysmod/addons/") - 1);
      if (lua_folder != path->npos && lua_folder + 5 < path->size())
        add_file(Realm::lua, path->substr(lua_folder + 5));
    }
    if (begins(*path, "garrysmod/data/")) add_file(Realm::data, path->substr(15));
  }
  for (const auto& package : generation.packages) {
    if (owners.contains(package.id) && package.source == "workshop") {
      const auto end = package.location.find_last_of("/\\");
      if (end != std::string::npos && end > 0) {
        const auto before = package.location.find_last_of("/\\", end - 1);
        const auto start = before == std::string::npos ? 0 : before + 1;
        const auto item = package.location.substr(start, end - start);
        if (!item.empty() && item.size() <= 20 &&
            std::all_of(item.begin(), item.end(), [](unsigned char c) { return std::isdigit(c); }))
          workshop_items_.insert(item);
      }
    }
    if (!owners.contains(package.id) || package.payload.empty()) continue;
    const auto path = normalize(package.payload);
    if (!path) continue;
    add_prefix(Realm::base, *path);
    if (begins(*path, "garrysmod/")) add_prefix(Realm::game, path->substr(10));
  }
  for (const std::string_view path : {"native-loader/status.json", "native-loader/session.json",
                                       "native-loader/rtx-session.txt"}) add_file(Realm::data, std::string(path));
}
bool OwnedPaths::owns_workshop_item(std::string_view item) const noexcept {
  try { return workshop_items_.contains(std::string(item)); }
  catch (...) { return false; }
}
bool OwnedPaths::hidden(std::string_view path, std::string_view realm) const noexcept {
  try {
    auto index = index_of(realm);
    // ADR 0370: any other search path (WORKSHOP, DOWNLOAD, THIRDPARTY, BSP, a mounted game's folder, an add-on's
    // title) is a part of the game's own and is judged as the game's. Answering "hidden" for everything there left a
    // server's Lua without any file: Sandbox's spawn menu lists a game's and an add-on's models through them.
    if (index >= files_.size()) index = static_cast<std::size_t>(Realm::game);
    auto name = normalize(path);
    if (!name) return true;
    // Every native loader package's archive holds native/ (its manifest and payload); GMod has no such folder.
    if (index == static_cast<std::size_t>(Realm::game) && (*name == "native" || begins(*name, "native/"))) return true;
    if (const auto wildcard = name->find_first_of("*?"); wildcard != name->npos) {
      name->resize(wildcard);
      while (!name->empty() && name->back() == '/') name->pop_back();
      if (name->empty()) return false;
    }
    if (files_[index].contains(*name) || dirs_[index].contains(*name)) return true;
    for (const auto& prefix : prefixes_[index])
      if (*name == prefix || begins(*name, prefix + "/")) return true;
    return false;
  } catch (...) { return true; }
}
}  // namespace nl::client
