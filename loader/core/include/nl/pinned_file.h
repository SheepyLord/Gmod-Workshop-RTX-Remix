#pragma once
#include <filesystem>
#include <string>
#include <string_view>
#include <vector>

namespace nl {
// Open the game root (following a junction or link at or above it, as the rest of the loader does), then
// each component relative to the handle of the one before, refusing a link or junction below the root.
// Every handle shares read, write and delete, as an ordinary reader does; each stays bound to what it
// opened, so a component renamed or replaced after its open cannot redirect the read. One handle
// determines the size and supplies all file bytes. Destruction releases the leaf and its ancestors.
class PinnedFile {
 public:
  PinnedFile(const std::filesystem::path& root, std::string_view relative);
  ~PinnedFile();
  PinnedFile(const PinnedFile&) = delete;
  PinnedFile& operator=(const PinnedFile&) = delete;
  std::string read(std::size_t limit) const;
#ifdef NL_TEST_HOOKS
  static std::size_t test_read_count() noexcept;
#endif
 private:
  void close() noexcept;
  std::vector<void*> chain_;
};
}  // namespace nl
