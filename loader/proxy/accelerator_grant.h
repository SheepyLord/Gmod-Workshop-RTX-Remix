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
// A marker name this loader writes: accelerator-<pid>-<creation time>.txt, both decimal.
bool marker_name(std::string_view name);
// Removes the markers in garrysmod/data/native-loader that no live process holds (a power cut or a bugcheck leaves
// one); a held marker refuses deletion and stays. Every start does it, as with the RTX session marker. Best effort.
void clear_stale_markers(const std::filesystem::path& root) noexcept;
// An empty result leaves all RTX add-ons hidden. Failures give a startup note.
std::unique_ptr<Grant> prepare(const std::filesystem::path& root, const config::Config& config,
                               const journal::Generation& generation, const status::Activation& activation,
                               std::string_view token, std::vector<std::string>& notes);
}
