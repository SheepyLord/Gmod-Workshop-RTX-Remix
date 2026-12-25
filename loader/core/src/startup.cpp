#include "nl/startup.h"
#include "nl/core.h"
#include "nl/content.h"
#include "nl/discovery.h"
#include "nl/enhancements.h"
#include "nl/fs.h"
#include "nl/paths.h"
#include <windows.h>
#include <algorithm>
#include <chrono>
#include <unordered_set>

namespace nl::startup {
namespace {
std::string workshop_id(const journal::Package& package) {
  return fs::utf8(fs::join({}, package.location).lexically_normal().parent_path().filename());
}

bool same_source(const journal::Package& deployed, const discovery::Candidate& candidate) {
  if (deployed.source != discovery::source_name(candidate.source)) return false;
  auto original = fs::join({}, deployed.location).lexically_normal().make_preferred();
  if (candidate.source == discovery::Source::workshop) {
    return fs::utf8(original.parent_path().filename()) == candidate.label;
  }
  auto proposed = candidate.location.lexically_normal().make_preferred();
  return CompareStringOrdinal(original.c_str(), -1, proposed.c_str(), -1, TRUE) == CSTR_EQUAL;
}
}  // namespace

namespace {
// An active decision deploys exactly this package (same id and manifest).
bool remains(const journal::Package& deployed, const planner::Plan& proposed) {
  return std::any_of(proposed.decisions.begin(), proposed.decisions.end(), [&](const auto& decision) {
    return decision.active && decision.item.package && decision.item.package->manifest.id == deployed.id &&
           decision.item.package->manifest_sha256 == deployed.manifest_sha256;
  });
}

bool withdrawal(const discovery::Candidate& candidate) {
  return candidate.account_withdrawal || candidate.disabled_by_user || candidate.unsubscribed;
}

// Why the deployed package's still-eligible source cannot deploy it now, if it cannot.
std::optional<std::string> source_problem(const journal::Package& deployed, const planner::Plan& proposed) {
  if (remains(deployed, proposed)) return std::nullopt;
  for (const auto& decision : proposed.decisions) {
    const auto& item = decision.item;
    // A disabled or unsubscribed Workshop item is the user's decision, not a source failure (ADR 0025).
    if (!same_source(deployed, item.candidate) || item.candidate.disabled_by_user || item.candidate.unsubscribed) continue;
    const auto loader = manifest::parse_version(nl::version());
    const bool incompatible = item.package && item.package->manifest.requires_loader && loader &&
        manifest::compare(*loader, *item.package->manifest.requires_loader) < 0;
    if (!item.problem.empty() || !item.package || incompatible) {
      const auto problem = !item.problem.empty() ? item.problem : incompatible ? "requires a newer loader" : "not loaded";
      return "allowlisted source " + item.candidate.label + " is unavailable or invalid (" + problem + ")";
    }
  }
  return std::nullopt;
}
}  // namespace

std::optional<std::string> keep_last_good_reason(const journal::Generation& current, const planner::Plan& proposed) {
  // When a still-eligible package's source is unavailable, the whole generation is kept, so a
  // download in progress never costs that package. A deployment that also withdraws a package
  // instead carries it forward (deploy::apply, carried_forward; ADR 0313).
  for (const auto& deployed : current.packages) {
    if (const auto why = source_problem(deployed, proposed)) return "kept " + deployed.id + " " + deployed.version + ": " + *why;
  }
  return std::nullopt;
}

std::set<std::string> withdrawn_packages(const journal::Generation& current, const planner::Plan& proposed) {
  std::set<std::string> out;
  for (const auto& deployed : current.packages) {
    if (remains(deployed, proposed)) continue;
    const bool withdrawn = std::any_of(proposed.decisions.begin(), proposed.decisions.end(), [&](const auto& decision) {
      return withdrawal(decision.item.candidate) && same_source(deployed, decision.item.candidate);
    });
    if (withdrawn) out.insert(deployed.id);
  }
  return out;
}

std::set<std::string> carried_forward(const journal::Generation& current, const planner::Plan& proposed) {
  const auto withdrawn = withdrawn_packages(current, proposed);
  std::set<std::string> out;
  for (const auto& deployed : current.packages) {
    if (!withdrawn.contains(deployed.id) && source_problem(deployed, proposed)) out.insert(deployed.id);
  }
  return out;
}

std::set<std::string> unsubscribed_previous(const journal::Generation& previous, const journal::Generation& current,
                                            const planner::Plan& proposed) {
  std::set<std::string> out;
  for (const auto& kept : previous.packages) {
    const bool in_current = std::any_of(current.packages.begin(), current.packages.end(),
                                        [&](const journal::Package& p) { return p.id == kept.id; });
    if (in_current) continue;
    const bool unsubscribed = std::any_of(proposed.decisions.begin(), proposed.decisions.end(), [&](const auto& decision) {
      return decision.item.candidate.unsubscribed && same_source(kept, decision.item.candidate);
    });
    if (unsubscribed) out.insert(kept.id);
  }
  return out;
}

std::set<std::string> deployed_workshop_items(const std::optional<journal::Journal>& journal) {
  return journal ? workshop_items(journal->current) : std::set<std::string>{};
}

std::set<std::string> workshop_items(const std::optional<journal::Generation>& generation) {
  std::set<std::string> ids;
  if (!generation) return ids;
  for (const auto& package : generation->packages) {
    if (package.source != discovery::source_name(discovery::Source::workshop)) continue;
    // The archive's folder is the item: .../workshop/content/4000/<id>/<name>.gma (as same_source reads it).
    ids.insert(workshop_id(package));
  }
  return ids;
}

namespace {
bool native(const journal::Package& p) {
  return !p.payload.empty() || p.remix || p.reshade || !p.module_dependencies.empty() || !p.session.empty();
}

// `deferred`: the deployer kept the last good generation because a still-eligible source is
// unavailable. A content-only package whose withdrawal waits for the next clean start does not then
// keep RTX off (0.16.0 does the same for GMod's own disable); a native one does.
std::optional<std::string> stored_workshop_refusal(const journal::Generation& generation, const config::Config& config,
                                                   const discovery::Environment& env,
                                                   const std::vector<discovery::Candidate>& candidates,
                                                   bool restoring, bool verify_files, bool deferred = false,
                                                   std::vector<std::string>* notes = nullptr) {
  if (discovery::account_policy(config, env) == discovery::AccountPolicy::shared) return std::nullopt;  // 0.16.0's policy
  for (const auto& p : generation.packages) {
    if (p.source != "workshop") continue;
    const auto id = workshop_id(p);
    const auto policy = discovery::account_policy(config, env, id);
    if (policy == discovery::AccountPolicy::shared) continue;  // this item's entry: 0.16.0's policy
    const auto state = env.account.state(id);
    const std::string prefix = "Workshop item " + id + ": ";
    if (policy == discovery::AccountPolicy::withheld)
      return prefix + (env.account.known ? std::string(account::explanation(state)) : env.account.reason) +
             "; workshop.account is \"required\"";
    const bool gmod_off = env.disabled_workshop.contains(id);
    if ((gmod_off || state != account::State::enabled) && deferred && !native(p)) {
      if (notes) notes->push_back(prefix + "withdrawal deferred to the next start, while another package's source is unavailable");
      continue;
    }
    if (gmod_off) return prefix + "disabled in GMod's addon list";
    if (state != account::State::enabled) return prefix + account::explanation(state);
    if (std::find(config.workshop.begin(), config.workshop.end(), id) != config.workshop.end()) continue;
    if (!config.subscribed_content) return prefix + "subscription content is turned off";
    const auto item = std::find_if(candidates.begin(), candidates.end(), [&](const auto& candidate) {
      return candidate.source == discovery::Source::workshop && candidate.label == id;
    });
    if (item == candidates.end() || item->unsubscribed || (restoring && item->shared_subscription != true))
      return prefix + "the shared Workshop record does not confirm a subscriber";
    // A removed native allowlist entry cannot regain native permissions through an earlier journal.
    if (native(p)) return prefix + "the native package is no longer allowlisted";
    if (!verify_files) continue;  // an ordinary deployment just validated its source archive
    manifest::Manifest content;
    for (const auto& file : generation.files) {
      if (file.package == p.id) content.files.emplace_back("native/root/" + file.path, manifest::FileInfo{});
    }
    if (const auto why = content::problem(content); !why.empty()) return prefix + why;
  }
  return std::nullopt;
}
}  // namespace

std::optional<std::string> workshop_refusal(const std::filesystem::path& root, const config::Config& config,
                                            const journal::Generation& generation, bool restoring,
                                            std::optional<account::State>* runtime_notice,
                                            const account::Subscriptions* account, bool deferred,
                                            std::vector<std::string>* notes) {
  if (config.workshop_account == config::WorkshopAccount::off) return std::nullopt;  // 0.16.0 recovery policy
  std::set<std::string> ids;
  for (const auto& p : generation.packages) if (p.source == "workshop") ids.insert(workshop_id(p));
  if (ids.empty()) return std::nullopt;

  auto env = config.workshop.empty() ? discovery::environment_in_library(root) : discovery::environment_for(root);
  env.deployed_workshop = ids;
  if (account) {  // the start's own reading: one account read per start
    env.account = *account;
    env.checked_account = true;
  } else {
    discovery::read_account(config, env);
  }
  if (runtime_notice && config.remix_enabled) {
    for (const auto& p : generation.packages) {
      if (!p.remix || p.source != "workshop") continue;
      const auto id = workshop_id(p);
      const auto policy = discovery::account_policy(config, env, id);
      const auto state = env.account.state(id);
      if (policy == discovery::AccountPolicy::withheld) *runtime_notice = account::State::unknown;
      else if (policy == discovery::AccountPolicy::account && state != account::State::enabled && !env.disabled_workshop.contains(id))
        *runtime_notice = state;
    }
  }
  const auto candidates = discovery::discover(config, env);
  return stored_workshop_refusal(generation, config, env, candidates, restoring, true, deferred, notes);
}

std::set<std::string> unsubscribed_packages(const journal::Generation& current, const planner::Plan& proposed) {
  std::set<std::string> out;
  for (const auto& deployed : current.packages) {
    const bool remains = std::any_of(proposed.decisions.begin(), proposed.decisions.end(), [&](const auto& decision) {
      return decision.active && decision.item.package && decision.item.package->manifest.id == deployed.id;
    });
    const bool unsubscribed = std::any_of(proposed.decisions.begin(), proposed.decisions.end(), [&](const auto& decision) {
      return decision.item.candidate.unsubscribed && same_source(deployed, decision.item.candidate);
    });
    if (unsubscribed && !remains) out.insert(deployed.id);
  }
  return out;
}

AfterDeployment after_deployment(const deploy::Report& deployment, bool pending) {
  if (!deployment.activation_error.empty()) {
    return {false, deployment.activation_error + (pending ? ". The interrupted transaction also needs recovery." : "")};
  }
  if (pending) return {false, "journal has a pending transaction; activation is unsafe until recovery"};
  if (deployment.ok()) return {true, "deployment state is ready"};
  if (deployment.blocked_by != deploy::Report::BlockedBy::none)
    return {true, "deployment deferred; using the current committed generation"};
  // M3 undoes a failed transaction in process; with no pending transaction left, the committed
  // generation is intact and runs as the last good one (ADR 0009).
  return {true, "deployment failed (" + (deployment.error.empty() ? std::string("did not complete") : deployment.error) +
                    "); using the current committed generation"};
}

namespace {
// A held, deferred or concurrent deployment can use a generation other than the one
// just planned. Rebuild the in-memory view only from this launch's authorized
// candidates, never from a path or an offset in a previous session's files.
void bind_committed(Prepared& prepared, const std::filesystem::path& root, const journal::Generation& current,
                    const planner::Plan& proposed) {
  auto& report = prepared.deployment;
  report.mounts.reset();
  if (!enhancements::supported(current)) return;
  std::unordered_set<std::string> physical;
  for (const auto& file : current.files) physical.insert(paths::fold(file.path));
  for (const auto& file : prepared.journal->originals) physical.insert(paths::fold(file.path));
  auto mounts = std::make_shared<enhancements::Registry>(false);
  for (const auto& saved : current.packages) {
    if (saved.source != "workshop" || native(saved)) continue;
    const auto found = std::find_if(proposed.decisions.begin(), proposed.decisions.end(), [&](const auto& d) {
      return d.active && d.item.package && same_source(saved, d.item.candidate) &&
             saved.id == d.item.package->manifest.id && saved.manifest_sha256 == d.item.package->manifest_sha256;
    });
    if (found == proposed.decisions.end()) {
      report.notes.push_back(saved.id + ": no matching authorized archive for this enhancement generation");
      continue;
    }
    const auto& manifest = found->item.package->manifest;
    try {
      std::vector<std::string> members;
      for (const auto& [file, info] : manifest.files) {
        if (!info.size || !paths::within(file, "native/root")) continue;
        const auto path = file.substr(sizeof("native/root/") - 1);
        if (physical.contains(paths::fold(path)) || !enhancements::mount_path(path)) continue;
        if (std::none_of(manifest.root_files.begin(), manifest.root_files.end(), [&](const auto& rf) {
              return rf.policy == manifest::Policy::replace_owned && paths::within(path, rf.path);
            })) continue;
        fs::refuse_links(root, path);
        if (fs::stat(fs::join(root, path)).exists) continue;
        if (!enhancements::eligible(*found, path) || !enhancements::direct_shape(*found, path))
          throw package::Error("the current archive cannot provide a verified member");
        members.push_back(path);
      }
      if (!members.empty()) mounts->add(*found, members, root, false);
    } catch (const std::exception& error) {
      report.notes.push_back(saved.id + ": enhancement archive unavailable: " + error.what());
    }
  }
  if (mounts->count()) report.mounts = std::move(mounts);
}
}  // namespace

Prepared prepare(const std::filesystem::path& root, std::uint32_t process_id, deploy::Progress* progress,
                 const std::function<void()>& on_enabled) {
  Prepared result;
  result.deployment.action = "apply";
  result.deployment.outcome = "skipped";
  const auto started = std::chrono::steady_clock::now();
  const journal::KeepParsed keep;  // its three reads of the journal parse it once (ADR 0312)
  bool account_in_use = false;  // the account's list (or its absence under "required") decided this start
  try {
    fs::refuse_links(root, config::kConfigPath);
    result.config = config::load(root);
    if (!result.config.from_file) {
      result.reason = "native-loader/config.json is absent";
    } else if (!result.config.enabled) {
      result.reason = "enabled is false in native-loader/config.json";
    } else {
      if (on_enabled) on_enabled();
      // Check before any deployment-side writes, including lock creation or stale-file cleanup.
      fs::refuse_links(root, journal::kPath);
      result.journal = journal::load(root);
      // Steam's library list only for an allowlisted Workshop item; the subscriptions alone come from
      // the library the game sits in (ADR 0027).
      discovery::Environment environment;
      if (!result.config.workshop.empty()) environment = discovery::environment_for(root);
      else if (result.config.subscribed_content) environment = discovery::environment_in_library(root);
      else if (result.config.workshop_account != config::WorkshopAccount::off && result.journal) environment = discovery::environment_in_library(root);
      else environment.game_root = root;
      environment.deployed_workshop = deployed_workshop_items(result.journal);
      const auto rollback_items = result.journal ? workshop_items(result.journal->previous) : std::set<std::string>{};
      discovery::read_account(result.config, environment, rollback_items);
      const auto candidates = discovery::discover(result.config, environment);
      const auto policy = discovery::account_policy(result.config, environment);
      account_in_use = policy != discovery::AccountPolicy::shared;
      result.account_subscriptions = policy == discovery::AccountPolicy::account;
      auto considered = planner::consider(candidates);
      deploy::Options options;
      options.exclude_process_id = process_id;
      options.keep_last_good = true;
      options.progress = progress;
      const auto loader = manifest::parse_version(nl::version());
      if (!loader) throw std::runtime_error("loader version is invalid");
      result.deployment = deploy::apply(root, considered, result.config,
                                       *loader, options);
      const auto& subscriptions = environment.account;
      const bool off = result.config.workshop_account == config::WorkshopAccount::off;
      std::string summary;
      if (off) summary = "off (workshop.account is \"off\": the shared Workshop record decides, as with loader 0.16.0)";
      else if (!environment.checked_account) summary = "not checked (no Workshop sources for this start)";
      else if (policy == discovery::AccountPolicy::account) summary = "known (" + subscriptions.reason + ")";
      else if (policy == discovery::AccountPolicy::withheld)
        summary = "unknown (" + subscriptions.reason + "); workshop.account is \"required\", so no Workshop package is "
                  "activated, installed, updated or removed in this start";
      else summary = "not used (" + subscriptions.reason + "); this start uses the shared Workshop record, as loader 0.16.0 does";
      result.deployment.notes.push_back(std::string(kAccountNote) + summary);
      for (const auto& candidate : candidates) {
        if (candidate.source != discovery::Source::workshop) continue;
        const auto& id = candidate.label;
        const auto state = subscriptions.state(id);
        const auto item_policy = discovery::account_policy(result.config, environment, id);
        std::string note = std::string(kItemNote) + id + ": ";
        if (item_policy == discovery::AccountPolicy::account) {
          note += std::string(account::name(state)) + " (" + account::explanation(state) + ")";
        } else if (item_policy == discovery::AccountPolicy::withheld) {
          note += "unknown (" + (subscriptions.known ? std::string(account::explanation(state)) : subscriptions.reason) +
                  "; left as it is)";
        } else {
          note += off ? "unchecked (workshop.account is off)"
                      : "unchecked (the account's list could not be used; the shared Workshop record decides)";
        }
        result.deployment.notes.push_back(std::move(note));
        const bool affected = candidate.account_withdrawal || item_policy == discovery::AccountPolicy::withheld;
        if (!result.config.remix_enabled || !affected || environment.disabled_workshop.contains(id)) continue;
        bool runtime = id == "3829070317" && !candidate.content_only;  // the bundled config, including a first install
        if (result.journal && result.journal->current) {
          for (const auto& p : result.journal->current->packages)
            if (p.remix && same_source(p, candidate)) runtime = true;
        }
        if (runtime) result.rtx_account_notice = item_policy == discovery::AccountPolicy::withheld ? account::State::unknown : state;
      }
      result.journal = journal::load(root);
      if (result.journal && result.journal->current) {
        for (const auto& package : result.journal->current->packages) {
          status::PackageSource entry{package.id, package.version, package.source, package.location, std::nullopt};
          if (package.source == "workshop") entry.label = workshop_id(package);
          for (const auto& candidate : candidates) {
            if (!same_source(package, candidate)) continue;
            entry.label = candidate.label;
            entry.time_updated = candidate.time_updated;
            break;
          }
          result.sources.push_back(std::move(entry));
        }
      }
      const auto next = after_deployment(result.deployment, result.journal && result.journal->pending);
      result.may_activate = next.may_activate;
      result.reason = next.reason;
      if (result.journal && result.journal->current) {
        const auto& current = *result.journal->current;
        const bool fallback = (result.deployment.outcome != "deployed" && result.deployment.outcome != "unchanged") ||
                              current.number != result.deployment.generation;
        // A deferred start needs both the start's permission and a fresh check of the actual
        // committed generation. A concurrent deployment may have changed it since discovery.
        // A carried run that failed and was undone left the generation the old "kept" kept (ADR 0313).
        const bool deferred = result.deployment.outcome == "kept" || (result.deployment.carried && !result.deployment.ok());
        auto why = stored_workshop_refusal(current, result.config, environment, candidates, false, fallback, deferred,
                                           &result.deployment.notes);
        if (!why && fallback && (account_in_use || !environment.checked_account))
          why = workshop_refusal(root, result.config, current, false, &result.rtx_account_notice,
                                 environment.checked_account ? &environment.account : nullptr, deferred);
        if (why) {
          result.reason = result.may_activate ? *why : result.reason + " (" + *why + ")";
          result.may_activate = false;
          result.workshop_withheld = true;
          if (!result.deployment.error.empty()) result.reason += " (" + result.deployment.error + ")";
        } else if (std::any_of(current.packages.begin(), current.packages.end(), [](const auto& p) { return p.remix.has_value(); })) {
          result.rtx_account_notice.reset();  // an eligible runtime is present; account filtering did not turn it off
        }
        if (!result.may_activate || result.workshop_withheld || !enhancements::supported(current)) {
          result.deployment.mounts.reset();
        } else if (fallback || result.deployment.carried) {
          // The held version may have been direct before its pack was explicitly
          // allowed. Re-run the narrower subscription and content checks for such
          // packs. The allowlist alone never grants access to archive ranges.
          auto content = result.config;
          for (const auto& p : current.packages)
            if (enhancements::rollback_candidate(p)) std::erase(content.workshop, workshop_id(p));
          if (content.workshop.size() != result.config.workshop.size()) {
            const auto checked = planner::consider(discovery::discover(content, environment));
            bind_committed(result, root, current, planner::make_plan(checked, content, *loader));
          } else {
            bind_committed(result, root, current, planner::make_plan(considered, result.config, *loader));
          }
        }
      }
    }
  } catch (const std::exception& error) {
    result.may_activate = false;
    if (account_in_use && result.journal && result.journal->current) {
      const auto& packages = result.journal->current->packages;
      result.workshop_withheld = std::any_of(packages.begin(), packages.end(), [](const auto& p) { return p.source == "workshop"; });
    }
    result.reason = error.what();
    result.deployment.outcome = "failed";
    result.deployment.error = error.what();
  }
  if (result.deployment.outcome == "skipped" && !result.reason.empty()) result.deployment.notes.push_back(result.reason);
  result.elapsed_ms = std::chrono::duration<double, std::milli>(std::chrono::steady_clock::now() - started).count();
  return result;
}
}  // namespace nl::startup
