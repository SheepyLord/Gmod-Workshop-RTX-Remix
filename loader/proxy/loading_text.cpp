// The loading window's pure parts: when it shows and what it says (ADR 0128).
#include "loading.h"
#include "presentation_data.h"
#include "nl/json.h"
#include <windows.h>
#include <algorithm>
#include <cstdio>
#include <limits>

namespace nl::proxy::loading {
namespace {
std::string lower(std::string_view value) {
  std::string out(value);
  for (auto& c : out) if (c >= 'A' && c <= 'Z') c += 'a' - 'A';
  return out;
}
void replace(std::string& text, std::string_view key, const std::string& value) {
  const auto at = text.find(key);
  if (at != std::string::npos) text.replace(at, key.size(), value);
}
}  // namespace

Mode mode(std::string_view environment) noexcept {
  try {
    const auto value = lower(environment);
    if (value == "0" || value == "off" || value == "false" || value == "no") return Mode::off;
    if (value == "always") return Mode::always;
  } catch (...) {
  }
  return Mode::automatic;
}

bool should_show(Mode mode, std::uint64_t elapsed_ms, std::uint64_t unpack_bytes) noexcept {
  if (mode == Mode::off) return false;
  if (mode == Mode::always) return true;
  if (elapsed_ms >= kSlowStartMs) return true;
  return elapsed_ms >= kGraceMs && unpack_bytes >= kMinimumUnpack;
}

int percent(std::uint64_t done, std::uint64_t total) noexcept {
  if (!total) return 0;
  if (done >= total) return 100;
  const auto value = static_cast<int>(static_cast<long double>(done) * 100.0L / static_cast<long double>(total));
  return value < 0 ? 0 : value > 99 ? 99 : value;  // 100 only once everything is unpacked
}

Catalog catalog(std::string_view language) {
  const auto catalogs = json::parse(presentation::kDiagnosticsLabels);
  const json::Value* english = catalogs.find("en");
  const json::Value* chosen = catalogs.find(language);
  if (!chosen || !chosen->is_object()) chosen = english;
  const auto label = [&](std::string_view key) -> std::string {
    if (const auto* value = chosen->find(key); value && value->is_string()) return value->as_string();
    if (const auto* value = english->find(key); value && value->is_string()) return value->as_string();
    return {};
  };
  Catalog text;
  text.title = label("loading_title");
  text.heading = label("loading_heading");
  text.body = label("loading_body");
  text.checking = label("loading_checking");
  text.unpacking = label("loading_unpacking");
  text.placing = label("loading_placing");
  text.starting = label("loading_starting");
  text.megabytes = label("loading_megabytes");
  text.gigabytes = label("loading_gigabytes");
  text.decimal = label("loading_decimal");
  return text;
}

std::string size_text(const Catalog& text, std::uint64_t bytes) {
  constexpr std::uint64_t kMiB = std::uint64_t{1} << 20;
  constexpr std::uint64_t kGiB = std::uint64_t{1} << 30;
  char number[32]{};
  if (bytes >= kGiB) {
    // One decimal, rounded down, so "2.1 GB of 2.1 GB" never shows before the end.
    const std::uint64_t tenths = bytes / (kGiB / 10);
    std::snprintf(number, sizeof(number), "%llu%s%llu", static_cast<unsigned long long>(tenths / 10),
                  text.decimal.empty() ? "." : text.decimal.c_str(), static_cast<unsigned long long>(tenths % 10));
    return std::string(number) + " " + text.gigabytes;
  }
  std::snprintf(number, sizeof(number), "%llu", static_cast<unsigned long long>(bytes / kMiB));
  return std::string(number) + " " + text.megabytes;
}

std::string status_text(const Catalog& text, std::uint32_t phase, std::uint64_t done, std::uint64_t total) {
  switch (phase) {
    case deploy::Progress::verifying:
      if (!total) return text.checking;
      return text.checking + "  " + size_text(text, (std::min)(done, total)) + " / " + size_text(text, total) +
             " (" + std::to_string(percent(done, total)) + "%)";
    case deploy::Progress::unpacking: {
      if (!total) return text.checking;
      auto line = text.unpacking;
      replace(line, "{done}", size_text(text, done < total ? done : total));
      replace(line, "{total}", size_text(text, total));
      replace(line, "{percent}", std::to_string(percent(done, total)));
      return line;
    }
    case deploy::Progress::placing: return text.placing;
    case deploy::Progress::starting: return text.starting;
    default: return text.checking;
  }
}

std::optional<DiskNotice> disk_notice(bool enabled_start, const config::Config& config, const deploy::Report& deployment,
                                     const std::optional<journal::Journal>& installed, std::string_view drive,
                                     std::string_view language) {
  if (!enabled_start || !config.from_file || !config.enabled || !config.remix_enabled || !deployment.space_failure) return {};
  const auto& f = *deployment.space_failure;
  const bool runtime_installed = installed && installed->current &&
      std::any_of(installed->current->packages.begin(), installed->current->packages.end(), [](const auto& p) {
        return p.remix.has_value() && !p.payload.empty();
      });
  const bool interrupted = runtime_installed && installed->pending.has_value();
  if ((runtime_installed && !interrupted) || (!f.installing_runtime && !interrupted) ||
      (deployment.ok() && !f.runtime_too_large)) return {};
  if (f.windows_error != 0 && f.windows_error != ERROR_DISK_FULL && f.windows_error != ERROR_HANDLE_DISK_FULL) return {};
  if (!f.windows_error && (!f.staging || !f.available)) return {};
  const auto catalogs = json::parse(presentation::kDiagnosticsLabels);
  const auto* labels = catalogs.find(language);
  if (!labels) labels = catalogs.find("en");
  const auto label = [&](std::string_view key) { return labels->find(key)->as_string(); };
  DiskNotice notice{label(interrupted ? "disk_interrupted" : "disk_heading"), {}, label("disk_continue")};
  const auto line = [&](const char* key, const char* slot, std::string value) {
    auto text = label(key);
    replace(text, slot, value);
    if (!notice.body.empty()) notice.body += '\n';
    notice.body += text;
  };
  line("disk_drive", "{drive}", std::string(drive));
  if (f.staging) line("disk_staging", "{bytes}", std::to_string(*f.staging));
  line("disk_reserve", "{mib}", std::to_string(f.reserve >> 20));
  if (f.available) line("disk_available", "{bytes}", std::to_string(*f.available));
  if (f.capacity) line("disk_capacity", "{bytes}", std::to_string(*f.capacity));
  const bool runtime_too_large = f.runtime_too_large || (!interrupted && f.capacity && *f.capacity < f.reserve);
  if (runtime_too_large || (f.staging && f.capacity && (*f.staging > *f.capacity || f.reserve > *f.capacity - *f.staging))) {
    notice.body += '\n' + label(runtime_too_large ? "disk_too_small" : "disk_selection_size");
  } else if (!f.windows_error) {
    // Compute the difference before adding the reserve, even at the uint64 boundary.
    const auto deficit = *f.staging - std::min(*f.staging, *f.available);
    const auto spare = *f.available - std::min(*f.staging, *f.available);
    const auto missing = deficit + std::min(f.reserve - std::min(spare, f.reserve),
                                            std::numeric_limits<std::uint64_t>::max() - deficit);
    line("disk_free", "{bytes}", std::to_string(missing));
  } else {
    notice.body += '\n' + label("disk_write");
  }
  return notice;
}

}  // namespace nl::proxy::loading
