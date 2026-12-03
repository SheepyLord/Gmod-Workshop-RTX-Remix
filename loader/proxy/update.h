#pragma once
#include "nl/update_files.h"
#include <memory>

namespace nl::proxy::updater {
struct Review {
  std::string bytes, signature, installed, message;
  std::optional<update::Record> record;
};
std::unique_ptr<update::Transport> source(const fs::Path& root);  // test target supplies its own definition
bool test_images() noexcept;
void check_ownership(const fs::Path& game_root);
void trial_checkpoint(const fs::Path& root);  // empty in production
void perform_swap(const fs::Path&, update::Store&, update::Journal&);
std::string image_version(const fs::Path& root, std::string_view relative, std::size_t slot,
                          const std::string& expected_hash);
Review review();
void install(const Review&);
void open_page(const Review&);
void window();  // on the review thread
void request() noexcept;
bool before_start() noexcept;  // false means plain proxy for this process
void acknowledge() noexcept;
void log(const fs::Path&, std::string_view message) noexcept;
}  // namespace nl::proxy::updater
