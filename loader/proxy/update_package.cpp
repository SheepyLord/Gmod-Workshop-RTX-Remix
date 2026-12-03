// ADR 0323: the loader update the RTX package delivers. The package (gmod-rtx-remix, from an allowlisted source)
// carries a released loader's signed record, its signature and its two DLLs as ordinary private payload under
// native/payload/loader/. They reach the updater through the same Transport interface as GitHub's release, so they
// pass exactly the checks an online record passes; nothing here contacts the network.
#include "update_package.h"
#include "../client/catalog.h"
#include "nl/fs.h"
#include "nl/json.h"
#include "nl/manifest.h"
#include "nl/paths.h"
#include "nl/sha256.h"
#include "nl/version.h"
#include <atomic>

namespace nl::proxy::updater {
namespace {
namespace u = nl::update;
std::atomic<bool> withheld{};
class PackageTransport final : public u::Transport {
 public:
  PackageTransport(fs::Path root, journal::Generation generation, std::string folder)
      : root_(std::move(root)), generation_(std::move(generation)), folder_(std::move(folder)) {}
  u::Response get(const std::string& url, std::size_t cap) override {
    // download() admits only the fixed record URL and the release asset URLs; the file is the URL's last part.
    const auto name = url.substr(url.find_last_of('/') + 1);
    if (!delivered_name(name)) return {404, {}, {}};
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
}  // namespace
std::string loader_folder(const fs::Path& root, const journal::Generation& generation, const config::Config& config) {
  const journal::Package* owner = nullptr;
  for (const auto& package : generation.packages) {
    if (package.id != client::kPackage) continue;
    if (owner) return {};
    owner = &package;
  }
  if (!owner || owner->payload.empty()) return {};
  if (!config.from_file || !config.enabled || !client::allowed_runtime_source(root, config, *owner)) return {};
  const auto folder = owner->payload + "/" + std::string(kPackageFolder);
  return paths::is_safe(folder + std::string(kRecordName)) ? folder : std::string{};
}
bool delivered(const fs::Path& root, const journal::Generation& generation, const config::Config& config) {
  const auto folder = loader_folder(root, generation, config);
  return !folder.empty() && fs::stat(fs::join(root, folder + std::string(kRecordName))).exists;
}
std::optional<bool> plainly_not_newer(const fs::Path& root, const journal::Generation& generation,
                                      const config::Config& config) noexcept {
  try {
    const auto folder = loader_folder(root, generation, config);
    if (folder.empty()) return {};
    const auto path = folder + std::string(kRecordName);
    fs::refuse_links(root, path);
    const auto record = json::parse(fs::read_file(fs::join(root, path), u::record_cap), {u::record_cap, 8, 512, 6000});
    const auto* disabled = record.find("disabled");
    const auto* revoked = record.find("revoked");
    const auto* release = record.find("release");
    const auto* version = release && release->is_object() ? release->find("version") : nullptr;
    // Only a plain release (not switched off, revoking nothing) is judged here; anything else takes the full path.
    if (!disabled || !disabled->is_bool() || disabled->as_bool() || !revoked || !revoked->is_array() ||
        !revoked->as_array().empty() || !version || !version->is_string())
      return {};
    const auto offered = manifest::parse_version(version->as_string());
    const auto running = manifest::parse_version(NL_VERSION_STRING);
    if (!offered || !running || !offered->build.empty()) return {};
    return manifest::compare(*offered, *running) <= 0;
  } catch (...) {
    return {};
  }
}
std::unique_ptr<u::Transport> package_source(const fs::Path& root, const journal::Generation& generation,
                                             const config::Config& config) {
  const auto folder = loader_folder(root, generation, config);
  if (folder.empty()) return nullptr;
  return std::make_unique<PackageTransport>(root, generation, folder);
}
std::unique_ptr<u::Transport> package_source(const fs::Path& root) {
  if (withheld) return nullptr;  // this start withheld its Workshop packages (ADR 0313): nothing of theirs is read
  const auto state = journal::load(root);
  if (!state || !state->current) return nullptr;
  return package_source(root, *state->current, config::load(root));
}
void set_package_withheld(bool value) noexcept { withheld = value; }
}  // namespace nl::proxy::updater
