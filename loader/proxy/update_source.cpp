#include "update.h"
#include "nl/update_http.h"
#include "nl/update_depots.h"
#ifdef NL_TEST_HOOKS
#include <windows.h>
#endif

namespace nl::proxy::updater {
#ifdef NL_TEST_HOOKS
namespace {
class Local final : public update::Transport {
 public:
  explicit Local(fs::Path root) : root_(std::move(root)) {}
  update::Response get(const std::string& url, std::size_t cap) override {
    const auto name = url.substr(url.find_last_of('/') + 1);
    update::WindowsStore store(root_);
    const auto bytes = store.read("native-loader/test-update-source/" + name, cap);
    return bytes ? update::Response{200, {}, *bytes} : update::Response{404, {}, {}};
  }

 private:
  fs::Path root_;
};
}  // namespace
std::unique_ptr<update::Transport> source(const fs::Path& root) { return std::make_unique<Local>(root); }
bool test_images() noexcept { return true; }
void check_ownership(const fs::Path& root) {
  update::check_steam_ownership(root, root.parent_path().parent_path().parent_path());
}
void trial_checkpoint(const fs::Path& root) {
  if (fs::stat(root / L"native-loader/test-update-source/fail-trial").exists) ExitProcess(83);
}
void perform_swap(const fs::Path& root, update::Store& disk, update::Journal& journal) {
  struct Checkpoint final : update::Store {
    const fs::Path& root;
    update::Store& inner;
    Checkpoint(const fs::Path& r, update::Store& s) : root(r), inner(s) {}
    std::optional<std::string> read(std::string_view p, std::size_t cap) override { return inner.read(p, cap); }
    std::string digest(std::string_view p, std::size_t cap) override { return inner.digest(p, cap); }
    void write(std::string_view p, std::string_view bytes) override { inner.write(p, bytes); }
    void place(std::string_view from, std::string_view to, const std::string& old, const std::string& next,
               std::size_t cap) override {
      inner.place(from, to, old, next, cap);
      if (to != "bin/win64/winmm.dll") return;
      const auto dir = root / L"native-loader/test-update-source";
      if (fs::stat(dir / L"interrupt-swap").exists) ExitProcess(84);
      for (unsigned i = 0; i < 1200 && fs::stat(dir / L"hold-swap").exists; ++i) Sleep(50);
    }
  } checkpoint(root, disk);
  update::swap(checkpoint, journal);
}
#else
std::unique_ptr<update::Transport> source(const fs::Path&) { return std::make_unique<update::GitHub>(); }
bool test_images() noexcept { return false; }
void check_ownership(const fs::Path& root) { update::check_steam_ownership(root, update::steam_client_root()); }
void trial_checkpoint(const fs::Path&) {}
void perform_swap(const fs::Path&, update::Store& disk, update::Journal& journal) { update::swap(disk, journal); }
#endif
}  // namespace nl::proxy::updater
