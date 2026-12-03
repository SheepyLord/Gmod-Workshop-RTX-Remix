#pragma once
#include "nl/config.h"
#include "nl/journal.h"
#include "nl/loader_update.h"
#include "nl/status.h"
#include "nl/fs.h"
#include <memory>
#include <optional>

namespace nl::proxy::updater {
// ADR 0321: under the RTX package's private payload (the package's native/payload/loader/).
inline constexpr std::string_view kPackageFolder = "loader/", kRecordName = "loader-update.json";
// The four names a delivered update may have: the record, its .sig, gmod-native-loader-<version>-{winmm,wsock32}.dll.
// Inline: activation (runtime.cpp, also linked into tests without the updater) uses it too.
inline bool delivered_name(std::string_view name) {
  if (name == kRecordName || name == std::string(kRecordName) + ".sig") return true;
  constexpr std::string_view stem = "gmod-native-loader-";
  for (const std::string_view dll : {std::string_view("-winmm.dll"), std::string_view("-wsock32.dll")}) {
    if (name.size() <= stem.size() + dll.size() || !name.starts_with(stem) || !name.ends_with(dll)) continue;
    if (update::valid_version(name.substr(stem.size(), name.size() - stem.size() - dll.size()))) return true;
  }
  return false;
}
// The RTX package's loader folder in that generation ("<payload>/loader/"), or empty: one owner, from an allowlisted
// source under this config.
std::string loader_folder(const fs::Path& root, const journal::Generation& generation, const config::Config& config);
// One existence check: does the committed generation's RTX package carry a loader update record?
bool delivered(const fs::Path& root, const journal::Generation& generation, const config::Config& config);
// The steady state (I1): read the record's version without verifying anything. True when it is a plain release (not
// switched off, revoking nothing) that is not newer than this loader; empty when it cannot tell (take the full path).
// Skipping on unverified data can only remove an offer.
std::optional<bool> plainly_not_newer(const fs::Path& root, const journal::Generation& generation,
                                      const config::Config& config) noexcept;
// The package's files as a Transport (the record URL and the release asset URLs map to them), or null when the
// committed generation has no RTX package from an allowlisted source. Every read is checked against the journal.
std::unique_ptr<update::Transport> package_source(const fs::Path& root, const journal::Generation& generation,
                                                  const config::Config& config);
// Reads the journal and the config itself (the review and the helper); null while this start withholds its Workshop
// packages (ADR 0313).
std::unique_ptr<update::Transport> package_source(const fs::Path& root);
void set_package_withheld(bool withheld) noexcept;
// Computed once per start, before activation, outside the loader lock: what the menu and status.json show.
// Only real refusals (untrusted, damaged, older, expired) are a line in the log.
std::optional<status::LoaderOffer> package_offer(const fs::Path& root, const journal::Generation& generation,
                                                 const config::Config& config) noexcept;
}  // namespace nl::proxy::updater
