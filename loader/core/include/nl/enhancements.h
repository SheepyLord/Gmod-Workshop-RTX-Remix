#pragma once
// A session's validated, read-only ranges in subscribed enhancement archives.
// This is a process-local data source, independent of the loader journal.
#include "nl/package.h"
#include "nl/journal.h"
#include "nl/planner.h"

#include <atomic>
#include <cstdint>
#include <filesystem>
#include <map>
#include <memory>
#include <string>
#include <string_view>
#include <vector>

namespace nl::enhancements {

inline constexpr std::string_view kMarker = "RTX_NL_GMA_MOUNTS";
inline constexpr std::size_t kMaxEntries = 1 << 20;
inline constexpr std::uint32_t kMaxPacketRead = 48 * 1024;

// A capability of the selected, trusted combined package. Never read it from the process environment.
bool supported(const planner::Plan& plan);
bool supported(const journal::Generation& generation);
bool mount_path(std::string_view relative);
// Reject array, volume and cube DDS sources on the 2D upload route. Check on
// first use or a changed manifest, not on every previously verified restart.
bool direct_shape(const planner::Decision& decision, std::string_view relative) noexcept;
bool eligible(const planner::Decision& decision, std::string_view relative);
// Record all comparable Workshop packages, including those deployed entirely as loose files.
// A rollback without its archive must prove there is no missing direct member.
bool rollback_candidate(const journal::Package& package);
void preserve_inventory(const std::filesystem::path& root, const package::Package& package);
bool needs_archive(const std::filesystem::path& root, const journal::Package& package, const journal::Generation& target);
// Retire only known, intact records after the last referencing generation goes.
void retire_metadata(const std::filesystem::path& root, const journal::Journal& before, const journal::Journal& after) noexcept;

struct Texture {
  std::string path;  // game-relative path, with forward slashes
  package::ArchiveMember member;
  std::uint64_t mtime;
  std::string sha256;
};

class Registry {
 public:
  explicit Registry(bool allow_cache_write = true) : allow_cache_write_(allow_cache_write) {}

  // Add one package only after all selected bytes have been verified against its manifest.
  // A dry run only counts items, without creating or updating a cache.
  void add(const planner::Decision& decision, const std::vector<std::string>& relative_paths,
           const std::filesystem::path& game_root, bool dry_run, std::atomic<std::uint64_t>* progress = nullptr);
  std::size_t count() const noexcept { return count_; }
  std::uint64_t bytes() const noexcept { return bytes_; }
  std::size_t archives() const noexcept { return archives_; }
  std::size_t cache_hits() const noexcept { return cache_hits_; }
  const std::vector<Texture>& textures() const noexcept { return textures_; }

  // Only packed packets keyed by the digest of their decoded content. No arbitrary path reads.
  std::uint32_t read_packed(std::string_view name, std::uint64_t packed_size, std::uint64_t offset,
                            void* out, std::uint32_t count) const noexcept;

  // Read only named DDS members from this registry, for enhancement editor previews and copies.
  std::uint32_t read_dds(std::string_view path, std::uint64_t offset, void* out, std::uint32_t count,
                         std::uint64_t* size, char* stamp) const noexcept;

 private:
  bool allow_cache_write_;
  std::map<std::string, std::size_t, std::less<>> dds_;
  std::size_t count_ = 0, archives_ = 0, cache_hits_ = 0;
  std::uint64_t bytes_ = 0;
  std::vector<Texture> textures_;
  std::map<std::pair<std::string, std::uint64_t>, package::ArchiveMember> packets_;
};

// Summary for nlctl, startup status and diagnostics. Never includes source paths.
std::string summary(const std::shared_ptr<Registry>& mounts);

}  // namespace nl::enhancements
