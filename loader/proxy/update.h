#pragma once
#include "nl/update_files.h"
#include <memory>

namespace nl::proxy::updater {
struct Review {
  std::string bytes, signature, installed, message;
  std::optional<update::Record> record;
  bool pending = false;  // an approved update waits for the exit: the window offers to withdraw it
  bool again = false;    // the offered version was rolled back here before: the player may choose it again
  std::string source{update::github_source};  // ADR 0323: "package" (delivered with the RTX package) or "github"
};
std::unique_ptr<update::Transport> source(const fs::Path& root);  // test target supplies its own definition
bool test_images() noexcept;
void trial_checkpoint(const fs::Path& root);  // empty in production
void trial_image_check(const fs::Path& root);  // empty in production; a test build can make the check fail
// Test seams, empty in production (ADR 0323): a pause before the helper's final check of its source; a note that a
// start took the full check of a delivered record; a start that withholds its Workshop packages.
void before_final_check(const fs::Path& root);
void trace(const fs::Path& root, std::string_view what) noexcept;
bool test_withheld() noexcept;
void perform_swap(const fs::Path&, update::Store&, update::Journal&);
std::string image_version(const fs::Path& root, std::string_view relative, std::size_t slot,
                          const std::string& expected_hash);
Review review(bool online);  // the package's offer; with `online` also GitHub's (the player's explicit check)
void install(const Review&, bool deliberate);
void withdraw();  // cancels an approved update that is still waiting; nothing has been replaced
void open_page(const Review&);
void window(bool online);  // on the review thread
void request(bool online) noexcept;
bool before_start() noexcept;  // false only while a swap is provably under way, or after two failed trials
void acknowledge() noexcept;
void log(const fs::Path&, std::string_view message) noexcept;
}  // namespace nl::proxy::updater
