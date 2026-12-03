// ADR 0321: the loader update the RTX package delivers. The package (gmod-rtx-remix, from an allowlisted source)
// carries a released loader's signed record, its signature and its two DLLs as ordinary private payload under
// native/payload/loader/. They reach the updater through the same Transport interface as GitHub's release, so they
// pass exactly the checks an online record passes; nothing here contacts the network.
#include "update_package.h"
#include "../client/catalog.h"
#include "nl/config.h"
#include "nl/fs.h"
#include "nl/journal.h"
#include "nl/paths.h"
#include "nl/sha256.h"

namespace nl::proxy::updater {
namespace {
namespace u = nl::update;
// The record and its signature under fixed names; each DLL under its release asset name.
bool safe_name(std::string_view name) {
  if (name.empty() || name.size() > 128) return false;
  for (const char c : name)
    if (!((c >= 'a' && c <= 'z') || (c >= '0' && c <= '9') || c == '-' || c == '.' || c == '+')) return false;
  return name.find("..") == name.npos;
}
class PackageTransport final : public u::Transport {
 public:
  PackageTransport(fs::Path root, journal::Generation generation, std::string folder)
      : root_(std::move(root)), generation_(std::move(generation)), folder_(std::move(folder)) {}
  u::Response get(const std::string& url, std::size_t cap) override {
    // download() admits only the fixed record URL and the release asset URLs; the file is the URL's last part.
    const auto name = url.substr(url.find_last_of('/') + 1);
    if (!safe_name(name)) return {404, {}, {}};
    const auto bytes = owned(folder_ + name, cap);
    return bytes ? u::Response{200, {}, *bytes} : u::Response{404, {}, {}};
  }
  // A payload file the journal records for the RTX package, read only if it is still the deployed bytes.
  std::optional<std::string> owned(const std::string& path, std::size_t cap) const {
    const auto folded = paths::fold(path);
    const journal::File* record = nullptr;
    for (const auto& file : generation_.files) {
      if (file.path.size() != path.size() || paths::fold(file.path) != folded) continue;
      if (record || file.package != client::kPackage) throw std::runtime_error("A delivered update file has conflicting ownership.");
      record = &file;
    }
    if (!record) return {};
    if (record->size > cap) throw std::runtime_error("A delivered update file exceeds its size limit.");
    fs::refuse_links(root_, path);
    const auto bytes = fs::read_file(fs::join(root_, path), cap);
    if (bytes.size() != record->size || sha256::of(bytes) != record->sha256)
      throw std::runtime_error("A delivered update file differs from what the loader deployed.");
    return bytes;
  }

 private:
  fs::Path root_;
  journal::Generation generation_;
  std::string folder_;
};
// The RTX package's loader folder in the committed generation, or empty: one owner, from an allowlisted source.
std::string loader_folder(const fs::Path& root, const journal::Generation& generation) {
  const journal::Package* owner = nullptr;
  for (const auto& package : generation.packages) {
    if (package.id != client::kPackage) continue;
    if (owner) return {};
    owner = &package;
  }
  if (!owner || owner->payload.empty()) return {};
  const auto config = config::load(root);
  if (!config.from_file || !config.enabled || !client::allowed_runtime_source(root, config, *owner)) return {};
  const auto folder = owner->payload + "/" + std::string(kPackageFolder);
  return paths::is_safe(folder + std::string(kRecordName)) ? folder : std::string{};
}
}  // namespace
bool delivered(const fs::Path& root, const journal::Generation& generation) {
  const auto folder = loader_folder(root, generation);
  return !folder.empty() && fs::stat(fs::join(root, folder + std::string(kRecordName))).exists;
}
std::unique_ptr<u::Transport> package_source(const fs::Path& root, const journal::Generation& generation) {
  const auto folder = loader_folder(root, generation);
  if (folder.empty()) return nullptr;
  return std::make_unique<PackageTransport>(root, generation, folder);
}
std::unique_ptr<u::Transport> package_source(const fs::Path& root) {
  const auto state = journal::load(root);
  if (!state || !state->current) return nullptr;
  return package_source(root, *state->current);
}
}  // namespace nl::proxy::updater
