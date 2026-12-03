#pragma once
#include <filesystem>
#include <string>
#include <string_view>
#include <vector>

namespace nl {
// Open each component relative to an already pinned ordinary directory. One handle determines
// the size and supplies all file bytes. Destruction releases the leaf and its ancestors.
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
