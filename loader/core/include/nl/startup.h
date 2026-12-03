#pragma once
// M4 start-up deployment policy. The CLI keeps M3 behavior; only prepare() opts into keep-last-good.
#include "nl/config.h"
#include "nl/deploy.h"
#include "nl/journal.h"
#include "nl/planner.h"
#include "nl/status.h"
#include <cstdint>
#include <filesystem>
#include <functional>
#include <optional>
#include <set>
#include <string>

namespace nl::startup {

// Pure: if a proposed change would lose a current package because its still-allowlisted source
// failed, return the reason to defer the entire deployment. Explicit removals, disabled items and
// unsubscribed Workshop items win (ADR 0025).
std::optional<std::string> keep_last_good_reason(const journal::Generation& current, const planner::Plan& proposed);

// The Workshop items the journal's current generation deployed packages from (discovery's
// deployed_workshop, ADR 0027). Empty without a journal or a current generation.
std::set<std::string> deployed_workshop_items(const std::optional<journal::Journal>& journal);

// Pure: the current packages the proposed plan removes because the user unsubscribed from their
// Workshop item. The deployer keeps no rollback copy of them, so all their files go (ADR 0025).
std::set<std::string> unsubscribed_packages(const journal::Generation& current, const planner::Plan& proposed);

// Pure: may start-up activate the committed generation after this deployment result? Not while the
// journal has a pending transaction. Otherwise yes: after a deployment, a deferral (contention or
// keep-last-good) or a failure M3 has undone, the committed generation is the last good one.
struct AfterDeployment {
  bool may_activate = false;
  std::string reason;
};
AfterDeployment after_deployment(const deploy::Report& deployment, bool pending);

struct Prepared {
  config::Config config;
  deploy::Report deployment;
  std::optional<journal::Journal> journal;
  bool may_activate = false;
  std::string reason;
  double elapsed_ms = 0;
  std::vector<status::PackageSource> sources;  // the committed generation's packages and their sources
};

// Missing/disabled/invalid config or invalid journal never reaches the deployer. Successful
// deployment (including held/kept generations), or contention with no pending transaction, may
// activate the current generation. No environment, command-line or DLL changes here. `progress`
// (optional) receives the deployer's phases and the bytes it unpacks, for the loading window.
// on_enabled runs immediately after validating the configuration, before discovery or deployment.
Prepared prepare(const std::filesystem::path& root, std::uint32_t process_id, deploy::Progress* progress = nullptr,
                 const std::function<void()>& on_enabled = {});

}  // namespace nl::startup
