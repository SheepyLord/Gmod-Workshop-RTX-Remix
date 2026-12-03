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
std::set<std::string> workshop_items(const std::optional<journal::Generation>& generation);

// Check a stored generation against this account, the current allowlist, GMod's own switch and
// the shared content subscription record before activating a fallback or restoring a rollback. Nothing
// is refused when the account's list does not take part (workshop.account "off", or an "auto" start
// whose list could not be read: 0.16.0's policy). `account`: the start's own reading, so a start reads
// the account once; without it the account is read here. `deferred`: see stored_workshop_refusal.
std::optional<std::string> workshop_refusal(const std::filesystem::path& root, const config::Config& config,
                                            const journal::Generation& generation, bool restoring = false,
                                            std::optional<account::State>* runtime_notice = nullptr,
                                            const account::Subscriptions* account = nullptr, bool deferred = false,
                                            std::vector<std::string>* notes = nullptr);

inline constexpr std::string_view kAccountNote = "Workshop subscriptions: ";
inline constexpr std::string_view kItemNote = "Workshop item ";

// Pure: the current packages the proposed plan removes because the user unsubscribed from their
// Workshop item. The deployer keeps no rollback copy of them, so all their files go (ADR 0025).
std::set<std::string> unsubscribed_packages(const journal::Generation& current, const planner::Plan& proposed);

// Pure: the current packages the plan withdraws by the user's decision, a mandatory withdrawal: a
// candidate from the same source the account switched off or does not list (`account_withdrawal`),
// GMod's addon list disabled (`disabled_by_user`) or Steam no longer records (`unsubscribed`), with
// no active decision keeping the package (ADR 0313).
std::set<std::string> withdrawn_packages(const journal::Generation& current, const planner::Plan& proposed);

// Pure: the current packages keep_last_good_reason would keep the whole generation for (no active
// decision keeps them and their still-eligible source is unavailable or invalid), minus the withdrawn
// ones. A deployment that withdraws a package carries these forward unchanged (ADR 0313).
std::set<std::string> carried_forward(const journal::Generation& current, const planner::Plan& proposed);

// Pure: the packages of the previous generation that the current one does not have and whose Workshop
// item Steam no longer records (an `unsubscribed` candidate of the same source). Their rollback copy is
// pruned in its own transaction, as ADR 0025 deletes an unsubscribed current package's (ADR 0313).
std::set<std::string> unsubscribed_previous(const journal::Generation& previous, const journal::Generation& current,
                                            const planner::Plan& proposed);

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
  std::optional<account::State> rtx_account_notice;
  bool account_subscriptions = false;  // the account's list was read and used in this start (the capability)
  bool workshop_withheld = false;  // another game, a hold or a failure left ineligible roots in place
};

// Missing/disabled/invalid config or invalid journal never reaches the deployer. Successful
// deployment (including held/kept generations), or contention with no pending transaction, may
// activate the current generation. No environment, command-line or DLL changes here. `progress`
// (optional) receives the deployer's phases and the bytes it unpacks, for the loading window.
// on_enabled runs immediately after validating the configuration, before discovery or deployment.
Prepared prepare(const std::filesystem::path& root, std::uint32_t process_id, deploy::Progress* progress = nullptr,
                 const std::function<void()>& on_enabled = {});

}  // namespace nl::startup
