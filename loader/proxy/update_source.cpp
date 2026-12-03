#include "update.h"
#include "nl/update_http.h"
#ifdef NL_TEST_HOOKS
#include "nl/status.h"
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
void trial_checkpoint(const fs::Path& root) {
  if (fs::stat(root / L"native-loader/test-update-source/fail-trial").exists) ExitProcess(83);
}
void before_final_check(const fs::Path& root) {
  // hold-final: the helper waits here, before it asks its source for the last time, while the test changes the package.
  const auto dir = root / L"native-loader/test-update-source";
  for (unsigned i = 0; i < 1200 && fs::stat(dir / L"hold-final").exists; ++i) Sleep(50);
}
void trace(const fs::Path& root, std::string_view what) noexcept {
  try {
    const auto file = root / L"native-loader/test-update-source/trace.txt";
    if (!fs::stat(file.parent_path()).exists) return;
    std::string line(what);
    line += "\r\n";
    HANDLE h = CreateFileW(file.c_str(), FILE_APPEND_DATA, FILE_SHARE_READ, nullptr, OPEN_ALWAYS, 0, nullptr);
    if (h == INVALID_HANDLE_VALUE) return;
    DWORD n{};
    WriteFile(h, line.data(), static_cast<DWORD>(line.size()), &n, nullptr);
    CloseHandle(h);
  } catch (...) {
  }
}
bool test_withheld() noexcept {
  wchar_t flag[4]{};
  return GetEnvironmentVariableW(L"NATIVE_LOADER_TEST_WITHHELD", flag, 4) == 1 && flag[0] == L'1';
}
void trial_image_check(const fs::Path& root) {
  if (fs::stat(root / L"native-loader/test-update-source/fail-image").exists)
    throw std::runtime_error("The test source failed the trial's image check.");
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
  // busy-swap stands in for a game that maps winmm.dll after the helper's last check: the first rename fails
  // with nothing replaced. The marker is used once.
  const auto busy_marker = root / L"native-loader/test-update-source/busy-swap";
  HANDLE busy = INVALID_HANDLE_VALUE;
  if (fs::stat(busy_marker).exists && DeleteFileW(busy_marker.c_str()))
    busy = CreateFileW((root / L"bin/win64/winmm.dll").c_str(), GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_DELETE,
                       nullptr, OPEN_EXISTING, 0, nullptr);
  struct Close {
    HANDLE h;
    ~Close() {
      if (h != INVALID_HANDLE_VALUE) CloseHandle(h);
    }
  } close_busy{busy};
  update::swap(checkpoint, journal);
  // The journal now says "trial" while the helper still holds the game lock: a start in this moment must wait.
  const auto dir = root / L"native-loader/test-update-source";
  for (unsigned i = 0; i < 1200 && fs::stat(dir / L"hold-trial").exists; ++i) Sleep(50);
}
#else
std::unique_ptr<update::Transport> source(const fs::Path&) { return std::make_unique<update::GitHub>(); }
bool test_images() noexcept { return false; }
void trial_checkpoint(const fs::Path&) {}
void trial_image_check(const fs::Path&) {}
void before_final_check(const fs::Path&) {}
void trace(const fs::Path&, std::string_view) noexcept {}
bool test_withheld() noexcept { return false; }
void perform_swap(const fs::Path&, update::Store& disk, update::Journal& journal) { update::swap(disk, journal); }
#endif
}  // namespace nl::proxy::updater
