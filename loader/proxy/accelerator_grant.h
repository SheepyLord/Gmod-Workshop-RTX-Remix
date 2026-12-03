#pragma once
#include "nl/status.h"
#include <memory>

namespace nl::proxy::accelerator {
inline constexpr std::string_view folder = "nlloadaccel";
enum class Start { active, off_by_choice, failed_or_unavailable };
bool allowed(Start start, bool opted_in, bool allowed_owner, bool verified);
struct Close { void operator()(void* handle) const; };
using Handle = std::unique_ptr<void, Close>;
struct Grant {
  std::string marker;
  std::vector<Handle> held;  // verified files, their directories and finally the delete-on-close marker
};
// An empty result leaves all RTX add-ons hidden. Failures give a startup note.
std::unique_ptr<Grant> prepare(const std::filesystem::path& root, const config::Config& config,
                               const journal::Generation& generation, const status::Activation& activation,
                               std::string_view token, std::vector<std::string>& notes);
}
