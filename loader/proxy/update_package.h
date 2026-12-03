#pragma once
#include "nl/journal.h"
#include "nl/loader_update.h"
#include "nl/status.h"
#include "nl/fs.h"
#include <memory>
#include <optional>

namespace nl::proxy::updater {
// ADR 0321: under the RTX package's private payload (the package's native/payload/loader/).
inline constexpr std::string_view kPackageFolder = "loader/", kRecordName = "loader-update.json";
// One existence check: does the committed generation's RTX package carry a loader update record?
bool delivered(const fs::Path& root, const journal::Generation& generation);
// The package's files as a Transport (the record URL and the release asset URLs map to them), or null when the
// committed generation has no RTX package from an allowlisted source. Every read is checked against the journal.
std::unique_ptr<update::Transport> package_source(const fs::Path& root, const journal::Generation& generation);
std::unique_ptr<update::Transport> package_source(const fs::Path& root);  // reads the journal itself (the helper)
// Computed once per start, before activation, outside the loader lock: what the menu and status.json show.
// Only when the package carries a record; every refusal is one line in the log and no offer.
std::optional<status::LoaderOffer> package_offer(const fs::Path& root, const journal::Generation& generation) noexcept;
}  // namespace nl::proxy::updater
