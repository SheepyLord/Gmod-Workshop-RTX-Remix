#include "accelerator_grant.h"
#include "../client/catalog.h"
#include "nl/fs.h"
#include "nl/memory.h"
#include "nl/paths.h"
#include "nl/sha256.h"
#include <windows.h>
#include <algorithm>
#include <array>
#include <map>
#include <set>

namespace nl::proxy::accelerator {
namespace {
constexpr std::string_view tree = "garrysmod/addons/nlloadaccel";
constexpr std::string_view autorun = "garrysmod/addons/nlloadaccel/lua/autorun/!!!!!nlloadaccel.lua";
constexpr std::string_view client_dll = "garrysmod/lua/bin/gmcl_nlfsaccel_win64.dll";
constexpr std::string_view server_dll = "garrysmod/lua/bin/gmsv_nlfsaccel_win64.dll";
bool module(std::string_view path) { return path == client_dll || path == server_dll; }
[[noreturn]] void refuse(const std::string& why) { throw std::runtime_error(why); }

Handle pin(const std::filesystem::path& root, const std::string& path, bool directory) {
  fs::refuse_links(root, path);
  const auto raw = CreateFileW(fs::long_path(fs::join(root, path)).c_str(), directory ? FILE_READ_ATTRIBUTES : GENERIC_READ,
      directory ? FILE_SHARE_READ | FILE_SHARE_WRITE : FILE_SHARE_READ, nullptr, OPEN_EXISTING,
      FILE_FLAG_OPEN_REPARSE_POINT | (directory ? FILE_FLAG_BACKUP_SEMANTICS : FILE_FLAG_SEQUENTIAL_SCAN), nullptr);
  if (raw == INVALID_HANDLE_VALUE) refuse("cannot hold " + path);
  Handle handle(raw);
  BY_HANDLE_FILE_INFORMATION info{};
  if (!GetFileInformationByHandle(raw, &info) || (info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) ||
      !!(info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) != directory) refuse("unexpected file type at " + path);
  return handle;
}
void verify(Grant& grant, const std::filesystem::path& root, const std::string& path, const journal::File& record) {
  auto file = pin(root, path, false);
  LARGE_INTEGER size{};
  if (!GetFileSizeEx(file.get(), &size) || size.QuadPart < 0 || static_cast<std::uint64_t>(size.QuadPart) != record.size)
    refuse("size changed at " + record.path);
  std::array<unsigned char, 32768> bytes;
  sha256::Hasher hash;
  for (auto remaining = record.size; remaining;) {
    const auto request = static_cast<DWORD>(std::min<std::uint64_t>(bytes.size(), remaining));
    DWORD got = 0;
    if (!ReadFile(file.get(), bytes.data(), request, &got, nullptr) || got != request) refuse("cannot read " + record.path);
    hash.update(bytes.data(), got);
    remaining -= got;
  }
  if (hash.finish_hex() != record.sha256) refuse("SHA-256 changed at " + record.path);
  grant.held.push_back(std::move(file));
}
void verify_files(Grant& grant, const std::filesystem::path& root, const journal::Generation& generation) {
  std::map<std::string, const journal::File*> files;
  std::set<std::string> directories{std::string(tree)};
  for (const auto& row : generation.files) {
    auto key = paths::fold(row.path);
    if (!paths::within(key, tree) && !module(key)) continue;
    if (row.package != client::kPackage || !files.emplace(key, &row).second) refuse("ambiguous owner at " + row.path);
    if (module(key)) continue;
    while (key.size() > tree.size()) {
      key.resize(key.rfind('/'));
      directories.insert(key);
    }
  }
  for (auto path : {autorun, client_dll, server_dll})
    if (!files.contains(std::string(path))) refuse("journal is missing " + std::string(path));
  // A module dependency would grant more native code than the two checked files.
  for (const auto& pkg : generation.packages)
    for (const auto& dep : pkg.module_dependencies)
      if (module(paths::fold(dep.module)) && !dep.load_first.empty()) refuse("accelerator declares a native dependency");
  for (const char* parent : {"garrysmod", "garrysmod/addons", "garrysmod/lua", "garrysmod/lua/bin"})
    grant.held.push_back(pin(root, parent, true));
  // Consume each expected record exactly once, hashing the actual spelling that GMod will see.
  // A case-sensitive directory can contain two entries for the same folded journal name.
  const auto verify_entry = [&](const std::string& path) {
    auto it = files.find(paths::fold(path));
    if (it == files.end()) refuse("unjournaled or duplicate entry at " + path);
    verify(grant, root, path, *it->second);
    files.erase(it);
  };
  std::vector<std::string> pending;
  for (const auto& entry : fs::list(root / "garrysmod/addons")) {
    const auto name = fs::utf8(entry.name);
    if (paths::fold(name) != folder) continue;
    if (!entry.directory || entry.link || !pending.empty()) refuse("ambiguous or linked accelerator folder");
    pending.push_back("garrysmod/addons/" + name);
  }
  while (!pending.empty()) {
    auto dir = std::move(pending.back());
    pending.pop_back();
    if (!directories.erase(paths::fold(dir))) refuse("unjournaled or duplicate directory at " + dir);
    grant.held.push_back(pin(root, dir, true));
    for (const auto& entry : fs::list(fs::join(root, dir))) {
      const auto path = dir + '/' + fs::utf8(entry.name);
      if (entry.link) refuse("link at " + path);
      if (entry.directory) pending.push_back(path);
      else verify_entry(path);
    }
  }
  for (const auto& entry : fs::list(root / "garrysmod/lua/bin")) {
    const auto path = "garrysmod/lua/bin/" + fs::utf8(entry.name);
    if (!module(paths::fold(path))) continue;
    if (entry.link || entry.directory) refuse("unexpected module file type at " + path);
    verify_entry(path);
  }
  if (!directories.empty()) refuse("missing directory at " + *directories.begin());
  if (!files.empty()) refuse("missing file at " + files.begin()->first);
}
void hold_marker(Grant& grant, const std::filesystem::path& root, const std::string& name) {
  const auto relative = std::string(status::kDirectory) + '/' + name;
  fs::refuse_links(root, relative);
  for (const auto dir : {std::string_view("garrysmod/data"), status::kDirectory}) {
    const auto path = fs::join(root, dir);
    if (!fs::stat(path).exists) {
      try { fs::win32().create_directory(path); }
      catch (const fs::Error& error) { if (error.code() != ERROR_ALREADY_EXISTS) throw; }
    }
    grant.held.push_back(pin(root, std::string(dir), true));
  }
  fs::refuse_links(root, relative);
  const auto raw = CreateFileW(fs::long_path(fs::join(root, relative)).c_str(), DELETE, FILE_SHARE_READ,
      nullptr, CREATE_NEW, FILE_FLAG_DELETE_ON_CLOSE | FILE_FLAG_OPEN_REPARSE_POINT, nullptr);
  if (raw == INVALID_HANDLE_VALUE) refuse("could not hold a fresh session marker");
  grant.held.push_back(Handle(raw));
}
}
void Close::operator()(void* handle) const { CloseHandle(handle); }
bool marker_name(std::string_view name) {
  constexpr std::string_view prefix = "accelerator-", suffix = ".txt";
  if (name.size() <= prefix.size() + suffix.size() || !name.starts_with(prefix) || !name.ends_with(suffix)) return false;
  const auto token = name.substr(prefix.size(), name.size() - prefix.size() - suffix.size());
  const auto dash = token.find('-');
  if (dash == 0 || dash == token.npos || dash + 1 == token.size() || token.size() > 32) return false;
  return std::all_of(token.begin(), token.end(), [](char c) { return c == '-' || (c >= '0' && c <= '9'); }) &&
         token.find('-', dash + 1) == token.npos;
}
void clear_stale_markers(const std::filesystem::path& root) noexcept {
  try {
    fs::refuse_links(root, std::string(status::kDirectory));
    const auto data = fs::join(root, status::kDirectory);
    if (!fs::stat(data).exists) return;
    for (const auto& item : fs::list(data)) {
      if (item.directory || item.link || !marker_name(fs::utf8(item.name))) continue;
      // A live grant holds its marker without delete sharing and with its deletion pending: this fails and it stays.
      DeleteFileW(fs::long_path(data / item.name).c_str());
    }
  } catch (...) {
    // A link on the path or a folder that cannot be listed: left alone.
  }
}
bool allowed(Start start, bool opted_in, bool allowed_owner, bool verified) {
  return start == Start::off_by_choice && opted_in && allowed_owner && verified;
}
std::unique_ptr<Grant> prepare(const std::filesystem::path& root, const config::Config& config,
                               const journal::Generation& generation, const status::Activation& activation,
                               std::string_view token, std::vector<std::string>& notes) {
  if (!config.from_file || !config.enabled || !config.accelerator_without_rtx) return {};
  const auto start = activation.outcome == "active" ? Start::active :
      activation.outcome == "inactive" && !activation.plan.activate && activation.plan.runtime_off_by_choice ?
      Start::off_by_choice : Start::failed_or_unavailable;
  if (start != Start::off_by_choice) return {};
  try {
    const auto owner = std::find_if(generation.packages.begin(), generation.packages.end(),
                                   [](const auto& p) { return p.remix && !p.payload.empty(); });
    const bool trusted = owner != generation.packages.end() && activation.plan.runtime_id == owner->id &&
                         owner->requires_remix && client::allowed_runtime_source(root, config, *owner) &&
                         std::count_if(generation.packages.begin(), generation.packages.end(),
                                       [&](const auto& p) { return p.id == owner->id; }) == 1;
    auto grant = std::make_unique<Grant>();
    if (trusted) verify_files(*grant, root, generation);
    if (!allowed(start, config.accelerator_without_rtx, trusted, !grant->held.empty()))
      refuse("the active runtime owner is not allowlisted for this grant");
    if (token != memory::process_token() || token.ends_with("-0")) refuse("process identity unavailable");
    grant->marker = "accelerator-" + std::string(token) + ".txt";
    hold_marker(*grant, root, grant->marker);
    return grant;
  } catch (const std::exception& error) {
    notes.emplace_back(std::string("accelerator without RTX withheld: ") + error.what());
    return {};
  }
}
}
