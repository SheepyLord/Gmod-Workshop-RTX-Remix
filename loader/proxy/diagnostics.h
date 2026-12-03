#pragma once

#include "nl/journal.h"
#include "nl/activate.h"
#include "nl/performance.h"
#include "loader_release.h"
#include "nl/status.h"
#include <cstdint>
#include <filesystem>
#include <optional>
#include <string>
#include <string_view>
#include <vector>

namespace nl::proxy::diagnostics {
struct GraphicsAdapter {
  std::string name;
  std::uint64_t memory = 0;
  unsigned vendor = 0;
};
struct System {
  std::string os;
  std::string cpu;
  unsigned threads = 0;
  std::uint64_t memory = 0;
  std::vector<GraphicsAdapter> graphics;
  std::optional<performance::Selection> performance_tier;
  bool rtx_active = false;
  std::string account_notice;  // this start's RTX item only, no account or Steam location
  std::optional<loader_release::Record> released_loader;
  std::optional<status::LoaderOffer> loader_update;  // ADR 0321: what the RTX package delivered and this start offers

  std::uint32_t process_id = 0;
  std::string session_token;
};
System query_system();
// ADR 0321: the start computes the package's offer once, before activation; the menu's data carries it in RTX starts.
void set_loader_offer(std::optional<status::LoaderOffer> offer);
// Pure selection for the menu: only an activating, permitted plan with a listed tier layer.
void set_performance_tier(System& system, const activate::Plan& plan, std::wstring_view command_line);
// Pure builder: no paths, account names, network identifiers or startup logs are exposed.
std::string serialize(const System& system, std::string_view version, std::string_view hash,
                      const journal::Generation& generation);
// Best-effort hardware query and hash of the installed bootstrap; failures remain display-only.
// With an effective plan, use the prepared session layers. Otherwise make a read-only preview.
std::string collect(const std::filesystem::path& root, const journal::Generation& generation,
                    const activate::Plan* effective = nullptr, std::string_view account_notice = {});
}  // namespace nl::proxy::diagnostics
