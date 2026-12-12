#include "nl/discovery.h"
#include "nl/gma.h"
#include "nl/fs.h"

#include "nl/manifest.h"
#include "nl/paths.h"
#include "nl/vdf.h"

#include <windows.h>

#include <algorithm>
#include <charconv>
#include <system_error>

namespace nl::discovery {

namespace {

namespace fs = std::filesystem;

fs::file_status checked_status(const fs::path& path) {
  std::error_code error;
  const auto status = fs::status(nl::fs::long_path(path), error);
  if (error && error != std::errc::no_such_file_or_directory && error != std::errc::not_a_directory)
    throw fs::filesystem_error("cannot inspect package source", path, error);
  return status;
}
bool is_dir(const fs::path& p) { return fs::is_directory(checked_status(p)); }
bool is_file(const fs::path& p) { return fs::is_regular_file(checked_status(p)); }

fs::path from_utf8(const std::string& text) {
  return fs::path(std::u8string(reinterpret_cast<const char8_t*>(text.data()), text.size()));
}

// The library from libraryfolders.vdf that lists app 4000, else any library with GMod's Workshop folder.
std::optional<fs::path> library_from_steam(const fs::path& steam_root) {
  const fs::path list = steam_root / "steamapps" / "libraryfolders.vdf";
  vdf::Node root;
  try {
    if (!is_file(list)) return std::nullopt;
    root = vdf::load(nl::fs::long_path(list));
  } catch (const std::exception&) {
    return std::nullopt;
  }
  const vdf::Node* folders = root.find("libraryfolders");
  if (!folders) return std::nullopt;
  std::optional<fs::path> fallback;
  for (const auto& [key, folder] : folders->children) {
    const vdf::Node* path = folder.find("path");
    if (!path || path->value.empty()) continue;
    const fs::path steamapps = from_utf8(path->value) / "steamapps";
    const vdf::Node* apps = folder.find("apps");
    if (apps && apps->find("4000")) return steamapps;
    try {
      if (!fallback && is_dir(steamapps / "workshop" / "content" / "4000")) fallback = steamapps;
    } catch (const fs::filesystem_error&) { continue; }
  }
  return fallback;
}

// Always absolute: the journal records this location, and start-up (keep-last-good) compares it with
// the location it finds itself, so a root given relative to some other working directory (nlctl)
// must not produce a different spelling of the same folder.
fs::path resolve(const fs::path& game_root, const std::string& configured) {
  const fs::path p = from_utf8(configured);
  return (p.is_absolute() ? p : fs::absolute(game_root) / p).lexically_normal();
}

bool ends_with_folded(const std::string& text, std::string_view suffix) {
  const std::string folded = paths::fold(text);
  return folded.size() >= suffix.size() && folded.compare(folded.size() - suffix.size(), suffix.size(), suffix) == 0;
}

std::string utf8(const fs::path& path) {
  const std::u8string text = path.u8string();
  return std::string(text.begin(), text.end());
}

// A development folder holds a package in either layout (ADR 0391): native/manifest.json, or a manifest.json in a
// folder directly under data_static/native-loader-package/. The package reader checks the rest when it loads it.
bool folder_lists_manifest(const fs::path& folder) {
  if (is_file(folder / fs::path(std::string(manifest::kManifestPath)))) return true;
  const fs::path packages = folder / "data_static" / "native-loader-package";
  if (!is_dir(packages)) return false;
  for (const auto& item : fs::directory_iterator(nl::fs::long_path(packages))) {
    if (is_file(item.path() / fs::path(std::string(manifest::kDataStaticManifest)))) return true;
  }
  return false;
}

// The reasons a content-only candidate's Workshop item no longer counts (ADR 0025, ADR 0111).
constexpr std::string_view kGone =
    "not subscribed: Steam no longer has the item (appworkshop_4000.acf), so a package it deployed is removed";
constexpr std::string_view kNotSubscribed =
    "not subscribed: Steam has it only because the game or a server downloaded it (or it was unsubscribed); "
    "content packages come only from subscriptions, so a package it deployed is removed";

}  // namespace

std::optional<bool> subscribed_by_an_account(std::string_view subscribedby) {
  bool account = false;
  std::size_t start = 0;
  for (;;) {
    const std::size_t comma = subscribedby.find(',', start);
    std::string_view part = subscribedby.substr(start, comma == std::string_view::npos ? std::string_view::npos : comma - start);
    while (!part.empty() && (part.front() == ' ' || part.front() == '\t')) part.remove_prefix(1);
    while (!part.empty() && (part.back() == ' ' || part.back() == '\t')) part.remove_suffix(1);
    if (!part.empty()) {
      // Steam writes 32-bit account ids; up to 20 digits also takes a 64-bit one. Anything else is a
      // record this code does not understand, which must neither add nor remove a package.
      if (part.size() > 20 || !std::all_of(part.begin(), part.end(), [](char ch) { return ch >= '0' && ch <= '9'; })) {
        return std::nullopt;
      }
      if (part.find_first_not_of('0') != std::string_view::npos) account = true;
    }
    if (comma == std::string_view::npos) return account;
    start = comma + 1;
  }
}

const char* source_name(Source source) {
  switch (source) {
    case Source::dev_folder: return "dev_folder";
    case Source::local: return "local";
    case Source::workshop: return "workshop";
  }
  return "?";
}

std::set<std::string> read_addonnomount(const fs::path& game_root) {
  std::set<std::string> ids;
  const fs::path file = game_root / "garrysmod" / "cfg" / "addonnomount.txt";
  try {
    if (!is_file(file)) return ids;
    const vdf::Node root = vdf::load(nl::fs::long_path(file));
    if (const vdf::Node* list = root.find("addonnomount")) {
      for (const auto& [key, item] : list->children) {
        if (!item.block && !item.value.empty()) ids.insert(item.value);
      }
    }
  } catch (const std::exception&) {
    // An unreadable list disables nothing; GMod itself would mount everything too.
  }
  return ids;
}

namespace {

Environment environment(const fs::path& game_root, bool ask_steam, const std::optional<fs::path>& steam_root) {
  Environment env;
  env.game_root = game_root;
  env.disabled_workshop = read_addonnomount(game_root);
  std::optional<fs::path> steamapps;
  const fs::path root = fs::absolute(game_root);
  if (paths::fold(utf8(root.parent_path().filename())) == "common" &&
      paths::fold(utf8(root.parent_path().parent_path().filename())) == "steamapps") {
    steamapps = root.parent_path().parent_path();
  } else if (const auto steam = !ask_steam ? std::nullopt : steam_root ? steam_root : account::steam_folder()) {
    steamapps = library_from_steam(*steam);
  }
  if (steamapps) {
    env.workshop_content = *steamapps / "workshop" / "content" / "4000";
    env.appworkshop_acf = *steamapps / "workshop" / "appworkshop_4000.acf";
  }
  return env;
}

}  // namespace

Environment environment_for(const fs::path& game_root, const std::optional<fs::path>& steam_root) {
  return environment(game_root, true, steam_root);
}

Environment environment_in_library(const fs::path& game_root) {
  return environment(game_root, false, std::nullopt);
}

void read_account(const config::Config& config, Environment& env, const std::set<std::string>& rollback_items) {
  if (config.workshop_account == config::WorkshopAccount::off) return;
  // is_dir throws when the folder cannot be inspected (ADR 0314); the content scan reports that
  // itself, and reading the account's list for it is harmless, so an unclear folder counts as there.
  bool content_folder = false;
  if (config.subscribed_content && env.workshop_content) {
    try {
      content_folder = is_dir(*env.workshop_content);
    } catch (const fs::filesystem_error&) {
      content_folder = true;
    }
  }
  if (!env.deployed_workshop.empty() || !rollback_items.empty() || !config.workshop.empty() || content_folder) {
    env.account = account::signed_in();
    env.checked_account = true;
    // A package only the previous generation holds enters discovery when the account does not list
    // its item: its candidate is a withdrawal (or 0.16.0's unsubscribe), never a new content source.
    for (const auto& id : rollback_items)
      if (account_policy(config, env, id) == AccountPolicy::account && env.account.state(id) == account::State::not_listed)
        env.deployed_workshop.insert(id);
  }
}

AccountPolicy account_policy(const config::Config& config, const Environment& env, std::string_view item) {
  if (config.workshop_account == config::WorkshopAccount::off || !env.checked_account) return AccountPolicy::shared;
  if (env.account.known && (item.empty() || env.account.state(item) != account::State::unknown)) return AccountPolicy::account;
  return config.workshop_account == config::WorkshopAccount::required ? AccountPolicy::withheld : AccountPolicy::shared;
}

std::vector<Candidate> discover(const config::Config& config, const Environment& env) {
  std::vector<Candidate> out;

  for (const std::string& entry : config.dev_folders) {
    Candidate c{Source::dev_folder, entry, resolve(env.game_root, entry), {}, {}, {}};
    try {
      if (!is_dir(c.location)) {
        c.problem = "folder not found";
      } else if (!folder_lists_manifest(c.location)) {
        c.problem = "no native/manifest.json or data_static/native-loader-package/<id>/manifest.json in the folder";
      }
    } catch (const fs::filesystem_error& error) { c.problem = error.what(); }
    out.push_back(std::move(c));
  }

  for (const std::string& entry : config.local) {
    Candidate c{Source::local, entry, resolve(env.game_root, entry), {}, {}, {}};
    try {
      if (!is_file(c.location)) {
        c.problem = "file not found";
      } else if (!ends_with_folded(entry, ".gma") && !ends_with_folded(entry, ".bin")) {
        c.problem = "not a .gma or .bin archive";
      }
    } catch (const fs::filesystem_error& error) { c.problem = error.what(); }
    out.push_back(std::move(c));
  }

  // Content-only packages from the subscribed items, without the allowlist (ADR 0027, ADR 0111).
  const bool subscribed = config.subscribed_content && env.workshop_content.has_value();
  vdf::Node acf;
  bool have_acf = false;
  if ((!config.workshop.empty() || subscribed) && !env.appworkshop_acf.empty()) {
    try {
      if (is_file(env.appworkshop_acf)) {
        acf = vdf::load(nl::fs::long_path(env.appworkshop_acf));
        have_acf = true;
      }
    } catch (const std::exception&) {
      // Without Steam's record the items still work; only the update details are missing, and no
      // installed item can be shown to be subscribed, so none is new content (ADR 0111).
    }
  }
  // Steam's record: installed items (with the version), and the items it keeps details for, which
  // include every subscribed one, even while its first download runs (RESEARCH.md section 22).
  const vdf::Node* app = have_acf ? acf.find("AppWorkshop") : nullptr;
  const vdf::Node* installed = app ? app->find("WorkshopItemsInstalled") : nullptr;
  const vdf::Node* details = app ? app->find("WorkshopItemDetails") : nullptr;
  // Whether an account on this computer subscribed to the item (ADR 0111). An item the game or a
  // server downloaded (client Lua's steamworks.DownloadUGC, which any server may call) is installed
  // and listed in both sections too, but its details have no `subscribedby`. Without a record that
  // has the details section, or with a value this code does not understand, Steam cannot tell us.
  const auto subscription = [&](const std::string& id) -> std::optional<bool> {
    if (!details || !details->block) return std::nullopt;
    const vdf::Node* item = details->find(id);
    if (!item) return false;  // Steam keeps no details for it: no account here subscribes
    if (!item->block) return std::nullopt;
    const vdf::Node* by = item->find("subscribedby");
    if (!by) return false;  // what a download without a subscription leaves (RESEARCH.md)
    if (by->block) return std::nullopt;
    return subscribed_by_an_account(by->value);
  };

  const auto workshop = [&](const std::string& id, bool content_only) {
    Candidate c{Source::workshop, id, {}, {}, {}, {}};
    c.content_only = content_only;
    if (content_only) c.shared_subscription = subscription(id);
    const auto policy = account_policy(config, env, id);
    const auto state = env.account.state(id);
    c.account_withdrawal = policy == AccountPolicy::account && state != account::State::enabled;
    if (installed) {
      if (const vdf::Node* item = installed->find(id)) {
        if (const vdf::Node* t = item->find("timeupdated")) {
          std::uint64_t value = 0;
          const auto [end, ec] = std::from_chars(t->value.data(), t->value.data() + t->value.size(), value);
          if (ec == std::errc() && end == t->value.data() + t->value.size()) c.time_updated = value;
        }
        if (const vdf::Node* m = item->find("manifest")) c.workshop_manifest = m->value;
      }
    }
    try {
      if (env.disabled_workshop.count(id)) {
        c.disabled_by_user = true;
        c.problem = "disabled in GMod's addon list (garrysmod/cfg/addonnomount.txt)";
      } else if (policy == AccountPolicy::withheld) {
        // "required" and the list or the item's entry could not be read: a problem, not a withdrawal,
        // so the deployer keeps the last good generation and nothing of the Workshop changes on disk.
        c.problem = std::string(env.account.known ? account::explanation(state) : env.account.reason.c_str()) +
                    "; workshop.account is \"required\", so the item is left as it is in this start";
      } else if (!env.workshop_content) {
        c.problem = "the Steam library holding GMod's Workshop folder was not found";
      } else {
        const fs::path folder = *env.workshop_content / fs::path(id);
        std::vector<fs::path> archives;
        const bool present = is_dir(folder);
        if (present) {
          for (const auto& item : fs::directory_iterator(nl::fs::long_path(folder))) {
            const std::string name = utf8(item.path().filename());
            if (is_file(item.path()) && (ends_with_folded(name, ".gma") || ends_with_folded(name, "_legacy.bin"))) {
              archives.push_back(folder / item.path().filename());
            }
          }
        }
        const bool recorded = (installed && installed->find(id)) || (details && details->find(id));
        if (content_only && c.shared_subscription == false) {
          // Content without the allowlist comes only from a subscription (ADR 0111). Steam's record
          // names no subscriber here: a server or the game downloaded the item, or the user
          // unsubscribed. Removed like an unsubscribed item (ADR 0025); the allowlist is unaffected.
          c.unsubscribed = true;
          c.problem = std::string(!recorded && !present ? kGone : kNotSubscribed);
        } else if (content_only && policy == AccountPolicy::account && !c.account_withdrawal && !c.shared_subscription.has_value()) {
          c.problem = "the shared Workshop record cannot confirm a subscriber; waiting for Steam";
        } else if (!present && app && !recorded) {
          // Steam lists it nowhere and its files are gone: the user unsubscribed (ADR 0025).
          c.unsubscribed = true;
          c.problem = std::string(kGone);
        } else if (!present) {
          c.problem = "not installed (subscribe in Steam and let it download)";
        } else if (archives.empty()) {
          c.problem = "no .gma or _legacy.bin archive in the item folder";
        } else if (archives.size() > 1) {
          c.problem = std::to_string(archives.size()) + " archives in the item folder; expected one";
        } else {
          c.location = archives.front();
        }
      }
    } catch (const fs::filesystem_error& error) { c.problem = error.what(); }
    // The account's list alone only ever withdraws with a rollback copy (ADR 0313): removal without
    // one stays with 0.16.0's own rules above (the shared record and the missing folder).
    if (c.account_withdrawal && !c.disabled_by_user && !c.unsubscribed) {
      c.disabled_by_user = true;
      c.location.clear();
      c.problem = account::explanation(state);
    }
    return c;
  };
  for (const std::string& id : config.workshop) out.push_back(workshop(id, false));
  if (!subscribed) {
    // Even if the library disappeared (or the content switch was turned off), a confirmed
    // account removal has its own recovery policy for a previously deployed item.
    for (const auto& id : env.deployed_workshop) {
      if (std::find(config.workshop.begin(), config.workshop.end(), id) != config.workshop.end()) continue;
      const auto policy = account_policy(config, env, id);
      if (policy == AccountPolicy::withheld ||
          (policy == AccountPolicy::account && env.account.state(id) != account::State::enabled))
        out.push_back(workshop(id, true));
    }
    return out;
  }

  // Every other subscribed item whose single .gma is a package, and every other deployed one, by id.
  const std::set<std::string> listed(config.workshop.begin(), config.workshop.end());
  const auto workshop_id = [](const std::string& name) {
    return !name.empty() && name.size() <= 20 && name[0] != '0' &&
           std::all_of(name.begin(), name.end(), [](char ch) { return ch >= '0' && ch <= '9'; });
  };
  std::set<std::string> found;
  std::error_code scan_error;
  fs::directory_iterator it, end;
  try {
    if (is_dir(*env.workshop_content)) it = fs::directory_iterator(nl::fs::long_path(*env.workshop_content), scan_error);
  } catch (const fs::filesystem_error& error) { scan_error = error.code(); }
  for (; !scan_error && it != end; it.increment(scan_error)) {
    const auto& entry = *it;
    const auto id = utf8(entry.path().filename());
    if (!workshop_id(id) || listed.count(id)) continue;
    const bool deployed = env.deployed_workshop.count(id) > 0;
    if (env.disabled_workshop.count(id) && !deployed) continue;
    if (!deployed && subscription(id) != true) continue;
    try {
      if (!is_dir(entry.path())) continue;
      std::vector<fs::path> archives;
      for (const auto& file : fs::directory_iterator(entry.path())) {
        if (ends_with_folded(utf8(file.path().filename()), ".gma") && is_file(file.path())) archives.push_back(file.path());
      }
      if (archives.size() == 1 && lists_native_manifest(archives.front())) found.insert(id);
    } catch (const fs::filesystem_error&) {
      found.insert(id);  // the checked item probe below records the reason without dropping its neighbours
    }
  }
  if (scan_error) {
    Candidate issue{Source::workshop, "subscribed content scan", *env.workshop_content, {}, {}, {}};
    issue.content_only = true;
    issue.problem = "could not enumerate subscribed content: " + scan_error.message();
    out.push_back(std::move(issue));
  }
  for (const std::string& id : env.deployed_workshop) {
    if (workshop_id(id) && !listed.count(id)) found.insert(id);
  }
  std::vector<std::string> order(found.begin(), found.end());
  std::sort(order.begin(), order.end(), [](const std::string& a, const std::string& b) {
    return a.size() != b.size() ? a.size() < b.size() : a < b;  // numeric: no leading zeros
  });
  for (const std::string& id : order) out.push_back(workshop(id, true));
  return out;
}

bool lists_native_manifest(const fs::path& archive) {
  try {
    gma::FileSource source(archive, gma::Links::follow_workshop);
    const gma::Index index = gma::read_index(source);
    // Either layout's manifest (ADR 0391). An archive with more than one is a candidate too: loading it says why it
    // is refused, where a scan that passed over it would say nothing.
    return std::any_of(index.entries.begin(), index.entries.end(),
                       [](const gma::Entry& e) { return manifest::manifest_name(e.path); });
  } catch (const std::exception&) {
    return false;  // unreadable, not a GMAD archive, or beyond the reader's limits
  }
}

}  // namespace nl::discovery
