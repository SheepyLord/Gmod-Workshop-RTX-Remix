#include "nl/enhancements.h"

#include "nl/content.h"
#include "nl/fs.h"
#include "nl/paths.h"
#include "nl/sha256.h"

#include <algorithm>
#include <array>
#include <cstring>
#include <limits>
#include <optional>
#include <set>
#include <stdexcept>
#include <unordered_map>
#include <unordered_set>

namespace nl::enhancements {
namespace {
constexpr std::string_view kProject = "gmod-rtx-remix";
constexpr std::string_view kWorkshop = "3829070317";
constexpr std::string_view kRoot = "native/root/";
constexpr std::string_view kCache = "native-loader/enhancements";
constexpr std::string_view kStamp = "gma-ranges-v1 ";
constexpr std::string_view kPackets = "/data_static/mmdhl/files/";

bool enabled(const manifest::Remix& runtime) {
  return std::any_of(runtime.env.begin(), runtime.env.end(), [](const auto& v) {
    return v.first == kMarker && v.second == "1";
  });
}

bool decimal(std::string_view text) {
  return !text.empty() && text.find_first_not_of("0123456789") == std::string_view::npos;
}
bool digest(std::string_view text) {
  return text.size() == 64 && text.find_first_not_of("0123456789abcdef") == std::string_view::npos;
}

bool workshop(const planner::Decision& decision) {
  const auto& c = decision.item.candidate;
  return decision.active && decision.item.problem.empty() && c.problem.empty() && decision.item.package &&
         c.source == discovery::Source::workshop && c.content_only && !c.unsubscribed && !c.disabled_by_user &&
         !c.account_withdrawal && c.shared_subscription == true && c.label.size() <= 20 && decimal(c.label) &&
         c.label != kWorkshop && c.label.front() != '0' && decision.item.package->manifest.id != kProject;
}

enum class Kind { loose, texture, packet };

// Only data with an actual range-aware consumer is virtual. Keep USD stages, scripts,
// add-on manifests, native modules and all other discovery files as normal files.
Kind classify(std::string_view path) {
  constexpr std::string_view mods = "rtx-remix/mods/";
  constexpr std::string_view addons = "garrysmod/addons/";
  if (path.starts_with(mods)) {
    path.remove_prefix(mods.size());
    const auto directory = path.find('/');
    if (!directory || directory == path.npos) return Kind::loose;
    path.remove_prefix(directory + 1);
    if (path.ends_with(".dds") && path.size() > 4) return Kind::texture;
    if (path.starts_with("textures-") && path.ends_with(".usdz") && path.size() > 14 &&
        decimal(path.substr(9, path.size() - 14))) return Kind::texture;
  } else if (path.starts_with(addons)) {
    path.remove_prefix(addons.size());
    const auto directory = path.find('/');
    if (!directory || directory == path.npos) return Kind::loose;
    path.remove_prefix(directory);
    if (path.starts_with(kPackets) && path.ends_with(".dat") && path.size() == kPackets.size() + 68 &&
        digest(path.substr(kPackets.size(), 64))) return Kind::packet;
  }
  return Kind::loose;
}

using Expected = std::unordered_map<std::string, const manifest::FileInfo*>;

// Let the same GMAD reader used to install loose files validate CRC, boundaries and layout.
// Hash without staging any data into the game folder.
class Verify final : public package::Sink {
 public:
  Verify(const Expected& expected, std::atomic<std::uint64_t>* progress) : expected_(expected), progress_(progress) {}
  void begin(const package::Entry& entry) override {
    const auto it = expected_.find(paths::fold(entry.path));
    if (it == expected_.end() || entry.size != it->second->size || hash_)
      throw package::Error("unexpected enhancement entry");
    expected_file_ = it->second;
    hash_.emplace();
  }
  void data(const unsigned char* bytes, std::size_t size) override {
    hash_->update(bytes, size);
    if (progress_) progress_->fetch_add(size, std::memory_order_relaxed);
  }
  void end() override {
    if (hash_->finish_hex() != expected_file_->sha256)
      throw package::Error("SHA-256 mismatch in Workshop enhancement data");
    hash_.reset();
  }

 private:
  const Expected& expected_;
  std::atomic<std::uint64_t>* progress_;
  const manifest::FileInfo* expected_file_ = nullptr;
  std::optional<sha256::Hasher> hash_;
};

struct Selection {
  std::string path;
  Kind kind;
  package::ArchiveMember entry;
  const manifest::FileInfo* info;
};

// Short, disposable verification receipt. It never supplies a file path, permission,
// offset or size. All names and extents come from a fresh, checked package index.
std::string proof(const package::Package& package, const std::vector<Selection>& files, const gma::Identity& id) {
  sha256::Hasher hash;
  const auto text = [&](std::string_view s) { hash.update(s.data(), s.size()); hash.update("\n", 1); };
  text(package.manifest_sha256);
  for (const auto value : {id.volume, id.file_id, id.size, id.created, id.mtime, id.changed}) text(std::to_string(value));
  for (const auto& f : files) {
    text(f.path);
    text(std::to_string(f.entry.offset));
    text(std::to_string(f.entry.size));
    text(std::to_string(f.entry.crc32));
  }
  return std::string(kStamp) + hash.finish_hex() + "\n";
}

std::string cache_path(std::string_view manifest) {
  if (!digest(manifest)) throw package::Error("invalid enhancement manifest digest");
  return std::string(kCache) + "/" + std::string(manifest) + ".verified";
}

// Include a checksum of the receipt and its key. Cleanup can then recognize
// unmodified generated files even after Steam has replaced the old archive.
std::string sealed(std::string_view manifest, std::string_view receipt) {
  auto text = std::string(receipt);
  text.pop_back();  // newline after the proof
  text += " " + sha256::of(std::string(manifest) + text).substr(0, 24) + "\n";
  return text;
}

bool recognized(std::string_view manifest, std::string_view receipt) {
  return receipt.starts_with(kStamp) && receipt.size() == kStamp.size() + 90 && receipt.back() == '\n' &&
         digest(receipt.substr(kStamp.size(), 64)) &&
         sealed(manifest, std::string(receipt.substr(0, kStamp.size() + 64)) + "\n") == receipt;
}

std::string cached(const std::filesystem::path& root, const std::string& path) {
  try {
    fs::refuse_links(root, path);
    const auto file = fs::join(root, path);
    if (fs::stat(file).exists) return fs::read_file(file, 128);
  } catch (const fs::Error&) {}
  return {};
}

// This small copy of the original manifest is a rollback record, independent of
// the disposable verification receipt. Its digest is already in schema 1. Never
// obtain a source path, data or authorization from it.
std::string inventory_path(std::string_view manifest) {
  if (!digest(manifest)) throw package::Error("invalid enhancement manifest digest");
  return std::string(kCache) + "/" + std::string(manifest) + ".manifest";
}

// A failed or interrupted write must not disable the pack or the cache on
// every future start. Create a fresh sibling exclusively and leave unknown
// temporary files, including any partial file from an older attempt, alone.
void store_metadata(const std::filesystem::path& root, const std::string& path,
                    std::string_view bytes, bool replace) {
  auto& disk = fs::win32();
  fs::refuse_links(root, path);
  const auto file = fs::join(root, path);
  if (!fs::stat(file.parent_path()).exists) disk.create_directory(file.parent_path());
  fs::refuse_links(root, path);
  fs::Parents parents(root);
  parents.pin(file);
  for (unsigned i = 0; i < 64; ++i) {
    const auto temp = fs::join(root, path + ".tmp" + (i ? std::to_string(i) : ""));
    if (fs::stat(temp).exists) continue;
    {
      const auto writer = disk.create_file(temp);
      writer->write(bytes.data(), bytes.size());
      writer->close();
    }
    disk.move(temp, file, replace);
    return;
  }
  throw package::Error("no available temporary name for Workshop metadata");
}

void remember(const std::filesystem::path& root, std::string_view manifest, const std::string& stamp) {
  try {
    const auto path = cache_path(manifest);
    fs::refuse_links(root, path);
    const auto file = fs::join(root, path);
    if (fs::stat(file).exists) {
      const auto before = fs::read_file(file, 128);
      if (!recognized(manifest, before)) return;
    }
    store_metadata(root, path, stamp, true);
  } catch (const std::runtime_error&) {
    // Without a receipt a later launch verifies the bytes again. The rollback inventory is independent.
  }
}
}  // namespace

bool supported(const planner::Plan& plan) {
  const auto* runtime = plan.runtime();
  if (!runtime || runtime->item.candidate.content_only) return false;
  const auto& m = runtime->item.package->manifest;
  return m.id == kProject && m.remix && enabled(*m.remix);
}

bool supported(const journal::Generation& generation) {
  for (const auto& package : generation.packages) {
    if (package.remix) return package.id == kProject && enabled(*package.remix);
  }
  return false;
}

void preserve_inventory(const std::filesystem::path& root, const package::Package& package) {
  const auto path = inventory_path(package.manifest_sha256);
  const auto file = fs::join(root, path);
  fs::refuse_links(root, path);
  if (!fs::stat(file).exists) {
    const auto text = package.contents->read(manifest::kManifestPath, package::kMaxManifestBytes);
    if (sha256::of(text) != package.manifest_sha256) throw package::Error("changed enhancement manifest");
    store_metadata(root, path, text, false);
  }
  if (sha256::of(fs::read_file(file, package::kMaxManifestBytes)) != package.manifest_sha256)
    throw package::Error("the enhancement rollback inventory does not match the manifest");
}

bool rollback_candidate(const journal::Package& p) {
  return p.source == "workshop" && !p.remix && !p.reshade && p.payload.empty() && p.session.empty() &&
         p.module_dependencies.empty() && p.id != kProject;
}

bool needs_archive(const std::filesystem::path& root, const journal::Package& saved, const journal::Generation& target) {
  if (!digest(saved.manifest_sha256)) return true;
  try {
    const auto path = inventory_path(saved.manifest_sha256);
    fs::refuse_links(root, path);
    const auto file = fs::join(root, path);
    if (!fs::stat(file).exists) return true;  // missing metadata cannot prove a physical rollback
    const auto text = fs::read_file(file, package::kMaxManifestBytes);
    if (sha256::of(text) != saved.manifest_sha256) return true;
    const auto manifest = manifest::parse(text);
    if (manifest.id != saved.id) return true;
    if (!content::problem(manifest).empty()) return false;  // could never have been served directly
    std::unordered_set<std::string> physical;
    for (const auto& f : target.files) if (f.package == saved.id) physical.insert(paths::fold(f.path));
    for (const auto& [source, info] : manifest.files) {
      if (!info.size || !paths::within(source, "native/root")) continue;
      const auto rel = paths::fold(std::string_view(source).substr(kRoot.size()));
      if (!mount_path(rel) || physical.contains(rel)) continue;
      for (const auto& decl : manifest.root_files)
        if (decl.policy == manifest::Policy::replace_owned && paths::within(rel, decl.path)) return true;
    }
    return false;  // all data in this particular rollback generation is physical
  } catch (const std::exception&) {
    return true;  // an unverifiable record cannot prove a complete physical rollback
  }
}

void retire_metadata(const std::filesystem::path& root, const journal::Journal& before, const journal::Journal& after) noexcept {
  try {
    std::set<std::string> old;
    for (const auto* gen : {&before.current, &before.previous}) {
      if (*gen) for (const auto& p : (*gen)->packages)
        if (rollback_candidate(p) && digest(p.manifest_sha256)) old.insert(p.manifest_sha256);
    }
    for (const auto* gen : {&after.current, &after.previous}) {
      if (*gen) for (const auto& p : (*gen)->packages) old.erase(p.manifest_sha256);
    }
    const auto remove = [&](const std::string& path, const std::string& expected, std::uint64_t limit) {
      fs::refuse_links(root, path);
      const auto file = fs::join(root, path);
      if (!fs::stat(file).exists) return;
      fs::Parents parents(root);
      parents.pin(file);
      fs::StableFile held(file, fs::StableFile::Access::mutate);
      const auto info = held.info();
      if (!info.readonly && info.size <= limit && held.hash().sha256 == expected) fs::win32().erase(held, parents);
    };
    for (const auto& manifest : old) {
      try {
        const auto path = cache_path(manifest);
        const auto receipt = cached(root, path);
        if (recognized(manifest, receipt)) remove(path, sha256::of(receipt), 128);
        remove(inventory_path(manifest), manifest, package::kMaxManifestBytes);
      } catch (const fs::Error&) {}  // leave locked or linked metadata untouched
    }
  } catch (...) {}  // best effort after commit, never invalidate a successful install
}

bool mount_path(std::string_view relative) {
  return paths::is_safe(relative) && classify(paths::fold(relative)) != Kind::loose;
}

bool direct_shape(const planner::Decision& decision, std::string_view relative) noexcept {
  try {
    if (!paths::fold(relative).ends_with(".dds")) return true;
    if (!workshop(decision)) return false;
    auto member = decision.item.package->contents->member(std::string(kRoot) + std::string(relative));
    if (!member) return false;
    // Shape filtering only. The normal DDS parser remains responsible for format
    // validation, and the archive reader still verifies every selected byte.
    std::array<unsigned char, 148> header{};
    const auto bytes = static_cast<std::size_t>((std::min)(member->size, std::uint64_t{148}));
    if (bytes < 128) return true;
    auto& file = member->archive;
    file.rewind();
    if (!file.skip(member->offset) || file.read(header.data(), bytes) != bytes) return false;
    if (std::memcmp(header.data(), "DDS ", 4)) return true;
    const auto u32 = [&](std::size_t at) {
      std::uint32_t field = 0;
      std::memcpy(&field, header.data() + at, sizeof(field));
      return field;
    };
    if ((u32(8) & 0x800000) || u32(24) > 1 || (u32(112) & (0xfe00 | 0x200000))) return false;
    if (std::memcmp(header.data() + 84, "DX10", 4) && std::memcmp(header.data() + 84, "GLI1", 4)) return true;
    return bytes == 148 && (!u32(132) || u32(132) == 3) && !(u32(136) & 4) && u32(140) <= 1;
  } catch (...) {
    return false;
  }
}

bool eligible(const planner::Decision& decision, std::string_view relative) {
  if (!workshop(decision)) return false;
  const auto name = paths::fold(relative);
  if (classify(name) == Kind::loose) return false;
  const auto& package = *decision.item.package;
  const auto member = package.contents->member(std::string(kRoot) + name);
  return member && member->size != 0;
}

void Registry::add(const planner::Decision& decision, const std::vector<std::string>& relative_paths,
                   const std::filesystem::path& root, bool dry_run, std::atomic<std::uint64_t>* progress) {
  if (relative_paths.empty()) return;
  if (!workshop(decision) || relative_paths.size() > kMaxEntries - count_)
    throw package::Error("ineligible Workshop enhancement or too many archive members");
  const auto& package = *decision.item.package;
  if (const auto why = content::problem(package.manifest); !why.empty()) throw package::Error(why);

  Expected expected;
  expected.reserve(package.manifest.files.size());
  for (const auto& [path, info] : package.manifest.files) expected.emplace(paths::fold(path), &info);
  std::vector<Selection> files;
  files.reserve(relative_paths.size());
  std::set<std::string> wanted;
  std::uint64_t total = 0;
  for (const auto& name : relative_paths) {
    const auto path = paths::fold(name);
    const auto kind = classify(path);
    const auto key = std::string(kRoot) + path;
    const auto info = expected.find(key);
    auto member = package.contents->member(key);
    if (kind == Kind::loose || !paths::is_safe(path) || info == expected.end() || !member || !member->size ||
        member->size != info->second->size || !wanted.insert(key).second ||
        member->offset > member->archive.size() || member->size > member->archive.size() - member->offset ||
        (!files.empty() && member->archive.native_handle() != files.front().entry.archive.native_handle()) ||
        member->size > (std::numeric_limits<std::uint64_t>::max)() - bytes_ - total)
      throw package::Error("invalid or unavailable enhancement archive range: " + name);
    total += member->size;
    files.push_back({path, kind, std::move(*member), info->second});
  }
  if (!dry_run) {
    const auto& archive = files.front().entry.archive;
    const auto id = archive.identity();
    const auto path = cache_path(package.manifest_sha256);
    // A missing file identity always requires a full content check.
    const auto stamp = id ? sealed(package.manifest_sha256, proof(package, files, *id)) : std::string{};
    const bool hit = id && cached(root, path) == stamp;
    if (!hit) {
      Verify verify(expected, progress);
      package.contents->extract(wanted, verify);
    } else if (progress) {
      progress->fetch_add(total, std::memory_order_relaxed);
    }
    if (id && archive.identity() != id) throw package::Error("enhancement archive changed during verification");
    if (allow_cache_write_) preserve_inventory(root, package);
    if (id && !hit && allow_cache_write_) {
      remember(root, package.manifest_sha256, stamp);
      // The inventory above is durable. A failed cache write costs another
      // verification, never permission to delete an original.
    }
    for (auto& f : files) {
      if (f.kind == Kind::texture) {
        if (f.path.ends_with(".dds")) dds_.emplace(f.path, textures_.size());
        textures_.push_back({std::move(f.path), std::move(f.entry), id ? id->mtime : 0, f.info->sha256});
      } else {
        // A packet is content addressed. The existing unpacker checks the decoded
        // digest and size again before making a model or a texture available.
        const auto leaf = f.path.substr(f.path.size() - 68, 64);
        packets_.try_emplace(std::make_pair(leaf, f.entry.size), std::move(f.entry));
      }
    }
    if (hit) ++cache_hits_;
  }
  ++archives_;
  count_ += files.size();
  bytes_ += total;
}

std::uint32_t Registry::read_packed(std::string_view name, std::uint64_t packed_size, std::uint64_t offset,
                                    void* out, std::uint32_t count) const noexcept {
  if (!digest(name) || count > kMaxPacketRead || offset > packed_size || count > packed_size - offset) return 0;
  try {
    const auto found = packets_.find({std::string(name), packed_size});
    if (found == packets_.end()) return 0;
    if (!count) return !out && offset == 0 ? 1u : 0u;
    if (!out) return 0;
    const auto& member = found->second;
    auto cursor = member.archive;
    cursor.rewind();
    if (!cursor.skip(member.offset + offset)) return 0;
    return static_cast<std::uint32_t>(cursor.read(out, count));
  } catch (...) {
    return 0;
  }
}
std::uint32_t Registry::read_dds(std::string_view path, std::uint64_t offset, void* out, std::uint32_t count,
                                 std::uint64_t* size, char* stamp) const noexcept {
  if (path.empty() || path.size() > paths::kMaxPathBytes || count > kMaxPacketRead) return 0;
  // Keys come only from validated, content-only texture members. The caller cannot
  // select a different file on disk, seek past a member, or name a nested archive.
  try {
    const auto found = dds_.find(paths::fold(path));
    if (found == dds_.end()) return 0;
    const auto& item = textures_.at(found->second);
    if (offset > item.member.size || count > item.member.size - offset) return 0;
    if (count) {
      if (!out) return 0;
      auto cursor = item.member.archive;
      cursor.rewind();
      if (!cursor.skip(item.member.offset + offset) || cursor.read(out, count) != count) return 0;
    } else if (out || offset) {
      return 0;
    }
    if (size) *size = item.member.size;
    if (stamp) std::copy_n(item.sha256.c_str(), 65, stamp);
    return count ? count : 1;
  } catch (...) {
    return 0;
  }
}

std::string summary(const std::shared_ptr<Registry>& mounts) {
  if (!mounts) return R"({"archives":0,"files":0,"bytes":0,"cache_hits":0})";
  return "{\"archives\":" + std::to_string(mounts->archives()) + ",\"files\":" + std::to_string(mounts->count()) +
         ",\"bytes\":" + std::to_string(mounts->bytes()) + ",\"cache_hits\":" + std::to_string(mounts->cache_hits()) + "}";
}
}  // namespace nl::enhancements
